# --- GitHub Actions OIDC federation -----------------------------------
#
# Lets GitHub Actions assume an AWS IAM role for the duration of a workflow
# run using a short-lived signed token, instead of storing a long-lived
# AWS access key as a GitHub secret. One role per entry in
# var.deploy_environments, each trusted only for GitHub Actions runs
# executing under the matching GitHub Environment (Settings > Environments
# in the repo) — so the "prod" role can only be assumed by a run deployed
# to the "prod" GitHub Environment, and likewise for "qc".

# Fetched live instead of hardcoded: GitHub's OIDC signing certificate
# thumbprint has rotated before, and a stale hardcoded value would silently
# break every workflow run's ability to authenticate until someone noticed
# and updated it by hand.
data "tls_certificate" "github_actions" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.github_actions.certificates[0].sha1_fingerprint]

  tags = {
    Name = "github-actions-oidc"
  }
}

data "aws_iam_policy_document" "github_trust" {
  for_each = var.deploy_environments

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Scopes trust to workflow runs deployed to this specific GitHub
    # Environment, e.g. "repo:elbasha94/dp-infra-terraform:environment:prod".
    # Without this, ANY workflow in the repo (any branch, any PR) could
    # assume the role.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_org}/${var.github_repo}:environment:${each.key}"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  for_each = var.deploy_environments

  name               = "github-actions-${each.key}-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_trust[each.key].json

  # Every workflow run gets fresh temporary credentials; capping session
  # duration limits how long a leaked/misused token stays useful.
  max_session_duration = 3600

  tags = {
    Name        = "github-actions-${each.key}-deploy"
    Environment = each.key
  }
}

# Permissions this role needs to run `terraform plan`/`apply` for one
# environment: manage its EC2/VPC/RDS resources, manage IAM resources
# *scoped to that environment's name prefix only*, and read/write only its
# own slice of the shared state bucket.
data "aws_iam_policy_document" "github_deploy" {
  for_each = var.deploy_environments

  # EC2/VPC/NAT/security-group/RDS actions don't support fine-grained
  # resource-level permissions for most create/describe calls (AWS's IAM
  # implementation for these services is action-level, not resource-level,
  # for anything before the resource exists) — so the practical ceiling
  # here is scoping by *action*, not by *resource*.
  statement {
    sid    = "ManageNetworkComputeAndDatabase"
    effect = "Allow"
    actions = [
      "ec2:*",
      "rds:*",
    ]
    resources = ["*"]
  }

  # IAM *does* support resource-level scoping by ARN, so the deploy role
  # can only touch roles/instance-profiles whose name already starts with
  # this environment's prefix (e.g. "prod-") — it structurally cannot
  # touch the other environment's IAM resources, or anything else in the
  # account.
  statement {
    sid    = "ManageOwnEnvironmentIamResources"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:CreateInstanceProfile",
      "iam:DeleteInstanceProfile",
      "iam:GetInstanceProfile",
      "iam:AddRoleToInstanceProfile",
      "iam:RemoveRoleFromInstanceProfile",
      "iam:TagInstanceProfile",
    ]
    resources = [
      "arn:aws:iam::*:role/${each.key}-*",
      "arn:aws:iam::*:instance-profile/${each.key}-*",
    ]
  }

  # Attaching a policy to a role it's allowed to manage is still a
  # privilege-escalation risk (attach a more powerful policy than
  # intended) unless pinned to the exact policy ARN modules/iam actually
  # uses.
  statement {
    sid    = "AttachOnlyTheSsmPolicy"
    effect = "Allow"
    actions = [
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
    ]
    resources = ["arn:aws:iam::*:role/${each.key}-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PolicyARN"
      values   = ["arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"]
    }
  }

  # PassRole is what lets `aws_instance.iam_instance_profile` actually
  # attach the role to an EC2 instance. Scoped both by role-name prefix and
  # by which AWS service it can be passed to, so this permission can't be
  # reused to hand the role to something other than EC2.
  statement {
    sid       = "PassOwnEnvironmentRoleToEc2"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::*:role/${each.key}-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  # Remote state access, scoped to this environment's own key prefix in
  # the shared bucket — the qc role cannot read or write prod's state, or
  # vice versa.
  statement {
    sid    = "ReadWriteOwnStatePrefix"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = ["${aws_s3_bucket.state.arn}/env/${each.key}/*"]
  }

  statement {
    sid       = "ListOwnStatePrefix"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["env/${each.key}/*"]
    }
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  for_each = var.deploy_environments

  name   = "${each.key}-deploy-permissions"
  role   = aws_iam_role.github_deploy[each.key].id
  policy = data.aws_iam_policy_document.github_deploy[each.key].json
}
