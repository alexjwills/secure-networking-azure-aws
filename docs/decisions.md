# Design decisions

## Deny VNet traffic in every workload NSG

Azure's default `AllowVnetInBound` rule covers peered VNets as well as the local one. Without my own deny, peering both spokes to the hub would let anything in the hub reach them. Each workload NSG allows what its subnet needs and denies other VNet traffic at priority 4000.

## Public network access disabled on storage

I didn't add a firewall rule for my own IP. With public access off, the private endpoint is the only way in, and the 403 from my laptop shows it. Terraform on my laptop can't reach the storage data plane either. The container is created with `storage_account_id`, through Resource Manager.

## Private DNS linked to one spoke

The zone is linked to the app spoke, where the client is. At a larger scale I'd link it to the hub and run Azure DNS Private Resolver for every spoke.

## Route tables in both directions

Azure Firewall is stateful and has to see the reply as well as the request. Each workload subnet sends the other spoke's range to the firewall. The firewall doesn't SNAT private traffic, so the data NSG allows the app subnet as the source.

## Bastion Basic

The free Developer tier doesn't work across peering, and the VMs are in spokes. Basic is billed by the hour and is built with `compute_enabled`.

## Audit before deny

Before assigning the Deny, I checked which resource groups already had a `project` tag. Existing groups keep working; new ones need the tag. The storage public access policy is set to Audit, which reports without blocking anything.

## Interface endpoints instead of NAT

The private instance can reach the three services Session Manager needs and nothing else. I built a NAT gateway for comparison. It opened the whole internet outbound and stays behind its own switch.

## S3 gateway endpoint with an endpoint-only bucket policy

The gateway endpoint is free and only adds a route. The bucket policy denies object actions, not every S3 action: a Deny on everything would also block me, and Terraform, from changing the bucket's settings and the policy itself. The policy is on a separate test bucket. On the state bucket it would have locked Terraform out of its own state.

## No role on the web instances

They serve a page and never call AWS. Their security group has no outbound rules either. Terraform removes AWS's default allow-all egress, and replies to the ALB still get back because security groups are stateful.

## `health_check_type = "ELB"`

The Auto Scaling group's default only replaces an instance when EC2 reports it as impaired. With ELB it also replaces one that the target group marks unhealthy, such as a running machine whose web server has stopped.

## Separate S3 backend for AWS state

Keeping AWS state in the Azure storage account would have made every AWS change depend on Azure and on two sign-ins. The bucket has versioning, encryption, Block Public Access and a TLS-only policy. Locking uses `use_lockfile` instead of a DynamoDB table.

## Exact provider versions

After HashiCorp's security incident in December 2026, I pinned the AWS provider to the version already in my lock files and didn't run `terraform init -upgrade`. Lock files are committed.

## Names in code

The S3 test bucket uses `bucket_prefix`, and AWS adds a unique suffix. The backend blocks name the state bucket and the state storage account. Both refuse anonymous and non-TLS access, and the storage account has shared keys turned off.
