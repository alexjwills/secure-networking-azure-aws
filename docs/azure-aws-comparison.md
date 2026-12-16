# Azure and AWS compared

How the same pieces worked on each side of this repo.

| | Azure | AWS |
| --- | --- | --- |
| Subnets | span the region | each in one availability zone |
| Internet access from a subnet | system route to the internet by default; inbound needs a public IP or a load balancer | only with a route to an internet gateway (public) or a NAT gateway (private) |
| Filtering | NSGs: allow and deny rules, priorities, stateful | security groups: allow only, stateful, can reference other groups |
| Admin access with no public IP | Bastion, billed hourly | SSM Session Manager, with the agent connecting out |
| Private access to a platform service | private endpoint with a `privatelink` private DNS zone | interface endpoint with private DNS; for S3 and DynamoDB, a free gateway endpoint that's a route |
| Refusing access from elsewhere | `public_network_access = "Disabled"` | bucket policy on `aws:SourceVpce` |
| VM identity | managed identity, token from IMDS with a `Metadata: true` header | instance profile role, IMDSv2 session token |
| Load balancer used | Standard Load Balancer, layer 4, client IP passed through | ALB, layer 7 proxy, client IP in `X-Forwarded-For` |
| Health check source | `168.63.129.16`, the `AzureLoadBalancer` tag | the ALB's own nodes, with its security group |
| Replacing failed servers | VM scale sets (not used here) | Auto Scaling group |
| Guardrails | Azure Policy | service control policies (written in [terraform-portfolio](https://github.com/alexjwills/terraform-portfolio), not deployed, as they need an AWS Organization) |
| Terraform state locking | blob lease | S3 lock file |
