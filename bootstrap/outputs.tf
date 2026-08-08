output "bucket_name" {
  value = aws_s3_bucket.state.bucket
}

output "deploy_role_arns" {
  description = "Paste these into GitHub as repo/environment variables (see bootstrap/README.md)."
  value       = { for env, role in aws_iam_role.github_deploy : env => role.arn }
}

output "oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.github.arn
}
