# secure-networking-azure-aws

Private networking in Azure and AWS, built and tested with Terraform.

On Azure: a hub and spoke network with Bastion, a storage account reachable only through a private endpoint, Azure Firewall between the spokes, a zone-redundant load balancer and Azure Policy. On AWS: a VPC with private instances reached through SSM Session Manager, VPC endpoints instead of a NAT gateway, an S3 bucket that only accepts requests through its gateway endpoint, and an Application Load Balancer in front of an Auto Scaling group. The last stage tests recovery: a deleted state file, a resource missing from state, and a full rebuild from code.

I built it between 28th November and 16th December 2026. It follows on from [abac-azure-container-apps](https://github.com/alexjwills/abac-azure-container-apps), where the storage account could still be reached from the internet. Each stage was applied, tested and torn down. Anything billed by the hour is behind a switch that defaults to off.

## Architecture

### Azure

```mermaid
flowchart LR
  me(("my IP"))
  subgraph hub["vnet-hub-tf 10.0.0.0/16"]
    bas["Bastion Basic"]
    afw["Azure Firewall Basic<br/>10.0.1.4"]
  end
  subgraph app["vnet-spoke-app-tf 10.1.0.0/16"]
    vmapp["vm-app-tf<br/>managed identity"]
    pe["private endpoint<br/>10.1.2.4"]
    web["vm-web-0 and vm-web-1<br/>zones 1 and 2"]
  end
  subgraph data["vnet-spoke-data-tf 10.2.0.0/16"]
    vmdata["vm-data-tf"]
  end
  st[("storage account<br/>public access disabled")]
  lb["Standard load balancer"]
  bas -- "SSH over peering" --> vmapp
  vmapp -- "TCP 22 via route table" --> afw
  afw -- "allowed by policy" --> vmdata
  vmapp -- "HTTPS, private DNS" --> pe --> st
  me -- "HTTP 80" --> lb --> web
```

### AWS

```mermaid
flowchart TB
  me(("my IP"))
  console(("me, in the console"))
  subgraph vpc["VPC 10.10.0.0/16"]
    subgraph pub["public subnets, eu-west-2a and 2b"]
      alb["Application Load Balancer"]
      nat["NAT gateway (optional)"]
    end
    subgraph priv["private subnets, eu-west-2a and 2b"]
      asg["Auto Scaling group<br/>one instance per zone"]
      ec2["ssm-test-tf<br/>no inbound rules"]
      vpce["interface endpoints<br/>ssm, ssmmessages, ec2messages"]
    end
    s3gw["S3 gateway endpoint<br/>route in the private route table"]
  end
  ssmsvc["AWS Systems Manager"]
  bucket[("test bucket<br/>endpoint-only policy")]
  me -- "HTTP 80" --> alb
  alb -- "HTTP 80" --> asg
  ec2 -- "HTTPS" --> vpce --> ssmsvc
  console --> ssmsvc
  ec2 -- "HTTPS" --> s3gw --> bucket
```

## What's deployed

### Azure (`azure/`)

- Hub VNet with `AzureBastionSubnet`, `AzureFirewallSubnet` and `AzureFirewallManagementSubnet`. Two spoke VNets, each peered with the hub and not with each other.
- An NSG on every workload subnet. Each allows only what that subnet needs and denies other VNet traffic at priority 4000.
- A storage account with public network access disabled, a private endpoint for blob, and a `privatelink.blob.core.windows.net` private DNS zone linked to the app spoke.
- Azure Firewall Basic with one network rule (TCP 22 from the app workload subnet to the data workload subnet), and route tables on both workload subnets pointing at it.
- Two Ubuntu VMs in different zones behind a Standard load balancer, serving a page with their hostname.
- Azure Policy: allowed locations and an audit on storage public access for the network resource group, and a required `project` tag on resource groups across the subscription.

### AWS (`aws/`)

- `bootstrap/`: an S3 bucket for Terraform state with versioning, encryption, Block Public Access and a TLS-only policy. Locking uses `use_lockfile`.
- A VPC with public and private subnets in two availability zones. The private route table has no route to the internet.
- A private EC2 instance with no inbound rules, reached through SSM Session Manager. IMDSv2 is required and its role can only use SSM.
- Interface endpoints for `ssm`, `ssmmessages` and `ec2messages`, and an optional NAT gateway for comparison.
- An S3 gateway endpoint and a test bucket whose policy denies object access from anywhere else.
- An ALB in the public subnets and an Auto Scaling group of two instances in the private subnets, with no role and no outbound access.

## Testing

Every stage was tested against the real build. A few of the results:

- From my laptop, the storage account returned `403 AuthorizationFailure` while a VM in the app spoke read the same blob over the private endpoint.
- Through Azure Firewall, SSH to the data VM connected and every other port failed. Port 80 looked open to `nc` because the firewall completes web handshakes itself, then returns `470` to a real request.
- The private EC2 instance had no internet access but could reach SSM and S3 through endpoints. My administrator user was refused by the bucket with an explicit deny.
- After I terminated an instance, the Auto Scaling group had a replacement serving traffic in about 1 minute 45 seconds.
- The Azure environment came back from code in 2 minutes 40 seconds (27 resources).

The full results are in [docs/testing.md](docs/testing.md).

## Usage

### Prerequisites

- Terraform 1.17, Azure CLI, AWS CLI v2
- Azure: a subscription with `Microsoft.Network` and `Microsoft.Compute` registered, and quota for the Basv2 VM family if you turn on the VMs
- Azure state: a storage account for the `azurerm` backend. Mine is created by `bootstrap/` in abac-azure-container-apps. Change the backend block in `azure/versions.tf` to point at yours.
- AWS: a CLI profile named `portfolio` with access to the account. Change the bucket name in `aws/bootstrap/main.tf` and `aws/versions.tf`, as bucket names are global.

### Azure

```bash
az login
export TF_VAR_subscription_id="$(az account show --query id -o tsv)"
export TF_VAR_my_ip="$(curl -s https://ifconfig.me)/32"   # needed for web_enabled

cd azure
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

The VMs read a public key from `~/.ssh/vm-app-tf.pub`:

```bash
ssh-keygen -t rsa -b 4096 -f ~/.ssh/vm-app-tf
```

Turn on a layer with its switch:

```bash
terraform plan -var="compute_enabled=true" -var="firewall_enabled=true" -out=tfplan
terraform apply tfplan
```

Connect to `vm-app-tf` from the portal through Bastion, using SSH private key authentication as `azureuser`.

### AWS

```bash
cd aws/bootstrap
terraform init
terraform apply

cd ..
terraform init
terraform plan -var="compute_enabled=true" -out=tfplan
terraform apply tfplan
```

Start a session on `ssm-test-tf` from Systems Manager, Session Manager in the console. The agent takes a minute or two to come online.

### Tearing down

A plain `terraform plan -out=tfplan` and `terraform apply tfplan` turns every switch off and removes the billable layers. `terraform destroy` removes the rest, including the Policy assignments. The AWS state bucket is kept on purpose; destroy it from `aws/bootstrap/` once it's empty.

## Configuration

| Variable | Folder | Default | Builds |
| --- | --- | --- | --- |
| `compute_enabled` | `azure/` | `false` | app and data VMs, VM identity and its storage role, Bastion |
| `firewall_enabled` | `azure/` | `false` | firewall policy, Azure Firewall Basic and its public IPs, route tables |
| `web_enabled` | `azure/` | `false` | web VMs, load balancer, web NSG |
| `compute_enabled` | `aws/` | `false` | SSM interface endpoints, test instance |
| `nat_enabled` | `aws/` | `false` | Elastic IP, NAT gateway, private default route |
| `web_enabled` | `aws/` | `false` | ALB, target group, launch template, Auto Scaling group |
| `subscription_id` | `azure/` | none | the Azure subscription |
| `my_ip` | both | `null` | the only source allowed to reach the load balancers; marked sensitive |

The VNets, VPC, subnets, NSGs, security groups, IAM role and S3 gateway endpoint are free and stay up. Bastion, Azure Firewall, the private endpoint, interface endpoints, NAT gateway and load balancers are billed by the hour.

## Repository layout

```
azure/
  versions.tf            providers, backend, variables
  main.tf                resource group, VNets, subnets, peerings, NSGs
  vm.tf                  app and data VMs, VM identity and storage role
  bastion.tf             Bastion Basic and its public IP
  storage.tf             storage account with public access disabled
  private-endpoint.tf    private DNS zone, VNet link, private endpoint
  firewall.tf            firewall policy, Azure Firewall Basic, route tables
  web.tf                 web VMs, load balancer, cloud-init
  policy.tf              Azure Policy assignments
aws/
  bootstrap/             S3 state bucket (local state)
  versions.tf            provider, S3 backend, variables
  main.tf                VPC, subnets, gateways, route tables, S3 gateway endpoint
  compute.tf             SSM role, security groups, interface endpoints, test instance
  s3-endpoint-test.tf    test bucket and its endpoint-only policy
  web.tf                 ALB, target group, launch template, Auto Scaling group
docs/
  testing.md             results for every stage
  findings.md            problems I ran into and how I traced them
  decisions.md           design choices and trade-offs
  azure-aws-comparison.md
```

## Known limitations

- Both load balancers listen on HTTP only.
- Web traffic is limited to one IP. A public service would sit behind a WAF or CDN.
- No flow logs or alerting on either cloud.
- The interface endpoints are in one zone to save cost.
- The Auto Scaling group has a fixed size of two and no scaling policy.
- Changes are applied from my laptop. There's no pipeline or automated tflint and Checkov run in this repo yet.
- The private DNS zone is linked to one spoke rather than served centrally from the hub.
- State versions in the AWS bucket can still be deleted by anyone with `s3:DeleteObjectVersion`. There's no Object Lock or replication.
- Nothing backs up data. Terraform rebuilds the storage account but not what was in it.

## Further reading

- [docs/testing.md](docs/testing.md)
- [docs/findings.md](docs/findings.md)
- [docs/decisions.md](docs/decisions.md)
- [docs/azure-aws-comparison.md](docs/azure-aws-comparison.md)
