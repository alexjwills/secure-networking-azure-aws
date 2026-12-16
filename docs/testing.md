# Testing

Results from each stage, in the order I built them. Everything here was run against the live build before it was torn down.

## Private VM through Bastion (Azure)

| Check | Result |
| --- | --- |
| `az vm list-ip-addresses` | private `10.1.1.4`, no public IP |
| `echo $SSH_CONNECTION` inside the VM | source `10.0.2.5`, in the Bastion subnet |
| IMDS network metadata | `publicIpAddress` empty |
| managed identity token from IMDS | `client_id` matched `id-vm-app-tf` |
| effective security rules on the NIC | SSH from the Bastion subnet at 100, deny `VirtualNetwork` at 4000, Azure defaults from 65000 |
| effective routes on the NIC | own VNet, the hub through peering, nothing for `10.2.0.0/16` |

With no route for the data spoke, traffic to it matches Azure's `10.0.0.0/8` system route, which has next hop None. The firewall stage adds route tables to override it.

## Private endpoint and private DNS (Azure)

The storage account has `public_network_access = "Disabled"`.

| | VM in the app spoke | My laptop |
| --- | --- | --- |
| DNS answer for the blob endpoint | `10.1.2.4` | a public IP |
| `PUT data/test.txt` with a bearer token | `201` | not attempted |
| `GET data/test.txt` | `200`, content returned | `403 AuthorizationFailure` |

The VM's token came from its managed identity through IMDS and was kept in a shell variable. `AuthorizationFailure` is the network layer refusing. A refusal from the role would be `AuthorizationPermissionMismatch`.

## Spoke to spoke through Azure Firewall

Firewall policy: one network rule, TCP 22 from `10.1.1.0/24` to `10.2.1.0/24`.

| Test from the app VM | Result |
| --- | --- |
| `nc -zv -w 5 10.2.1.4 22` | connected |
| `nc -zv -w 5 10.2.1.4 80` | "succeeded" |
| `curl http://10.2.1.4/` | `470`, "Action: Deny. Reason: No rule matched." |
| `nc -zv -w 5 10.2.1.4 3389` | timed out |
| `ping -c 3 10.2.1.4` | 100% loss |

Effective routes on the app VM's NIC showed `10.2.1.0/24` via VirtualAppliance `10.0.1.4` (source User) next to the system `10.0.0.0/8` route to None. They also showed a `10.1.2.4/32` InterfaceEndpoint route, added by Azure for the private endpoint. The port 80 result is explained in [findings.md](findings.md).

## Load balancer (Azure)

Two VMs in zones 1 and 2, an HTTP probe on `/`, and a zone-redundant public IP.

| Test | Result |
| --- | --- |
| first requests | timed out, `DipAvailability` 0% (see [findings.md](findings.md)) |
| after the probe rule | health 100% for both backends |
| bursts of 8 requests | each burst mostly on one VM; both served over time |
| `az vm stop` on vm-web-0, one request every 2 seconds | about 15 seconds without a reply, then all from vm-web-1 |
| `az vm start` on vm-web-0 | health 4%, 75%, then 100% |

Azure's load balancer chooses a backend by hashing the connection, not in turn.

## Azure Policy

| Policy | Test | Result |
| --- | --- | --- |
| Allowed locations (Deny), network resource group | VNet in UK West | `RequestDisallowedByPolicy` |
| Require `project` tag (Deny), subscription | `az group create` with no tags | `RequestDisallowedByPolicy`, `evaluationDetails` showing the missing tag |
| same | with `--tags project=policy-test` | created, then deleted |
| Storage public network access (Audit), network resource group | storage account with public access on | created, then `NonCompliant` after `az policy state trigger-scan` |

## Private EC2 through SSM (AWS)

Run inside a Session Manager session on `ssm-test-tf`.

| Test | Result |
| --- | --- |
| `whoami; hostname -I` | `ssm-user`, `10.10.11.15` |
| IMDS request without a token | `401` |
| IMDS request with a token from `PUT /latest/api/token` | role name `ec2-ssm-instance-tf` |
| `getent hosts ssm.eu-west-2.amazonaws.com` | `10.10.11.46`, the interface endpoint |
| `curl https://example.com` | `000` |
| same, with `nat_enabled=true` | `200` |
| `curl https://checkip.amazonaws.com` with NAT on | the NAT gateway's Elastic IP |
| `aws ec2 describe-route-tables` with the instance role | `UnauthorizedOperation` |

I only read the role name from the metadata service. Credentials stayed in shell variables and weren't printed.

## ALB and Auto Scaling group (AWS)

Before the test, 8 requests split 4 and 4 between the two instances. I then ran `aws ec2 terminate-instances` on one of them while requesting the page every 2 seconds.

| Time | Result |
| --- | --- |
| 19:23:23 | last reply from the instance being terminated |
| 19:23:25 to 19:23:29 | three `502 Bad Gateway` |
| 19:23:36 and 19:23:44 | two timeouts |
| 19:23:48 onwards | all replies from the remaining instance |
| 19:25:09 | first reply from the replacement instance, in the same zone as the one terminated |

The errors are explained in [findings.md](findings.md).

## S3 through a gateway endpoint (AWS)

The private route table sends the S3 prefix list for eu-west-2 to the gateway endpoint. The test bucket's policy denies `s3:GetObject` and `s3:PutObject` unless `aws:SourceVpce` matches that endpoint.

| Test | Result |
| --- | --- |
| private route table | `10.10.0.0/16` to `local`; prefix list `pl-...` to `vpce-...` |
| `getent hosts s3.eu-west-2.amazonaws.com` on the instance | public S3 addresses |
| `curl https://example.com` on the instance | `000` |
| upload and read a file from the instance | both worked |
| upload from my laptop, as an administrator | `AccessDenied`, "with an explicit deny in a resource-based policy" |
| `aws s3api get-object` on the instance's file from my laptop | `AccessDenied`, explicit deny |

## Recovery

| Scenario | What I did | Plan before recovery | Recovery | Result |
| --- | --- | --- | --- | --- |
| State file deleted | `aws s3 rm` on the AWS state file, 25 resources in state | `24 to add` | deleted the S3 delete marker | `No changes` |
| One resource missing from state | `terraform state rm aws_vpc_endpoint.s3` | `1 to add, 1 to change` | `import` block with the endpoint ID | `1 to import`, then `No changes` |
| Environment gone | Azure destroyed two days earlier | `27 to add` | `terraform apply` | 27 resources in 2 minutes 40 seconds, then `No changes` |

The "1 to change" was the bucket policy. Its condition uses the endpoint's ID, which Terraform no longer knew. After the Azure rebuild, the private endpoint had written its DNS record again (`10.1.2.4`). The blob from the private endpoint test didn't come back, as it was deleted with the storage account.
