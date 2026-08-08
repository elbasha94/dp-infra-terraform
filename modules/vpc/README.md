# modules/vpc

Creates one VPC per environment with 2 public + 2 private subnets (one pair per
AZ), an Internet Gateway, a single NAT Gateway, and the route tables that tie
it together.

## What gets created

- `aws_vpc` — the network itself.
- `aws_internet_gateway` — lets public subnets reach/be reached from the internet.
- `aws_subnet` × 2 (public) — bastion, LB, and the NAT Gateway live here.
- `aws_subnet` × 2 (private) — masters, workers, and RDS live here; no direct
  route to the internet.
- `aws_eip` + `aws_nat_gateway` — lets private-subnet instances make *outbound*
  internet calls (e.g. `apt update`, pulling container images) without being
  reachable from the internet.
- `aws_route_table` × 2 (public/private) + `aws_route_table_association` — decide,
  per subnet, where traffic to `0.0.0.0/0` goes.

## Study questions

**Q: Why do masters/workers/RDS live in private subnets instead of just using
security groups to block inbound traffic on public subnets?**
A: A public subnet's route table sends `0.0.0.0/0` to the Internet Gateway,
which is enough for an instance with a public IP to be reachable directly —
security groups are the *only* thing stopping traffic then. A private subnet
has no route to the IGW at all, so there's no path in from the internet
regardless of security group misconfiguration. Defense in depth: two layers
have to fail, not one.

**Q: Why does a private subnet need a NAT Gateway at all if it has no public
route?**
A: Masters/workers still need *outbound* internet access — to pull container
images, download `kubeadm`/`kubelet` packages, hit package repos, etc. The NAT
Gateway sits in a public subnet, has its own Elastic IP, and forwards
outbound traffic on behalf of private instances while translating the
response back — but it never allows a connection to be *initiated* from the
outside. `aws_route_table "private"` is what tells private subnets to send
`0.0.0.0/0` traffic to the NAT Gateway instead of nowhere.

**Q: Why `aws_eip` before `aws_nat_gateway`?**
A: A NAT Gateway needs a stable public IP to present as the source address for
all the outbound traffic it forwards. AWS doesn't auto-allocate one — you
provision an Elastic IP (`aws_eip`) yourself and pass its `allocation_id` into
`aws_nat_gateway`.

**Q: Why only *one* NAT Gateway instead of one per AZ?**
A: Cost — each NAT Gateway has an hourly charge plus per-GB data processing
charge, and this is a playground/study environment, not a production SLA
target. The tradeoff: if the AZ hosting the NAT Gateway goes down, *every*
private subnet loses outbound internet access, even the one in the healthy
AZ, since both private route tables point at the same NAT Gateway. A
production setup would deploy one NAT Gateway per AZ and give each AZ's
private route table its own NAT Gateway, so an AZ failure only affects
that AZ.

**Q: What does `map_public_ip_on_launch = true` do on the public subnets?**
A: Without it, an EC2 instance launched into that subnet gets no public IP by
default even though the subnet *can* route to the internet — you'd have to
explicitly request one per-instance. Setting it on the subnet makes it the
default for anything launched there (bastion, LB).

**Q: Why two route tables instead of one shared by all four subnets?**
A: The public and private subnets need genuinely different `0.0.0.0/0`
targets (Internet Gateway vs NAT Gateway). One route table can only have one
default route, so they have to be split by tier.
