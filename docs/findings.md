# Findings

Things that didn't behave the way I expected, and how I traced them.

## VM sizes failing for two different reasons

**Symptom:** four VM sizes failed in a row in UK South.

**Checks:** three returned `SkuNotAvailable` and one returned `OperationNotAllowed`. `az vm list-skus --size Standard_B2ats_v2 --all` showed that size restricted in zone 3 only. `az vm list-usage` showed most newer families at a limit of 0 cores on this subscription.

**Cause:** `SkuNotAvailable` is Azure's capacity: no spare hardware for that size in the region for this subscription. `OperationNotAllowed` was my quota for the Basv2 family, which was 0.

**Fix:** requested a quota increase for Basv2 (approved automatically within minutes) and pinned the VMs to zones with capacity.

## Arguments renamed in azurerm 5.x

**Symptom:** the editor flagged `public_network_access_enabled` as deprecated without naming a replacement. Examples online didn't match my provider.

**Checks:** `terraform providers schema -json` lists every argument the installed provider accepts, with types and deprecations.

**Cause:** azurerm 5.x replaced the boolean with `public_network_access`, a string. The private DNS zone link takes `private_dns_zone_id` instead of a zone name and resource group. Most published examples are for 3.x or 4.x.

**Fix:** used the installed provider's schema as the reference.

## A blocked port looking open through Azure Firewall

**Symptom:** `nc -zv` to the data VM on port 80 reported success. No firewall rule allows port 80 and the data NSG only allows 22.

**Checks:** `curl` to the same address returned status `470` with "Action: Deny. Reason: No rule matched. Proceeding with default action." Port 3389 timed out.

**Cause:** on ports 80 and 443, Azure Firewall completes the TCP handshake itself to read the HTTP request and check application rules. The handshake `nc` saw was with the firewall. The request was then denied. Other ports are dropped without a reply.

**Fix:** none needed. Through Azure Firewall, a real request is a better test than a port check.

## The load balancer's health probe blocked by my own NSG rule

**Symptom:** requests to the load balancer timed out although both VMs were running.

**Checks:** `az vm run-command invoke` on a VM showed cloud-init finished, the service active and the page served locally. The load balancer's `DipAvailability` metric was 0% for both backends.

**Cause:** health probes come from `168.63.129.16`, which is covered by the `VirtualNetwork` service tag. My deny rule at 4000 matched the probes before Azure's default `AllowAzureLoadBalancerInBound` at 65001. With every backend marked down, the load balancer had nowhere to send requests.

**Fix:** an allow rule for the `AzureLoadBalancer` service tag on port 80 at priority 200. Health went to 100% and the page loaded.

## A policy test refused by Azure, not by the policy

**Symptom:** creating a VNet in West Europe, to test the allowed locations policy, was refused.

**Checks:** the error code was `RequestDisallowedByAzure` with "The selected region is currently not accepting new customers", not `RequestDisallowedByPolicy`.

**Cause:** West Europe restricts new subscriptions. Azure refused the request before my policy was evaluated.

**Fix:** ran the test in UK West and got `RequestDisallowedByPolicy` naming my assignment.

## 502s after terminating an instance

**Symptom:** three `502 Bad Gateway` responses and two timeouts after I terminated one of two healthy instances.

**Checks:** the target group kept the terminated instance until its health checks failed. The other instance then took every request.

**Cause:** `aws ec2 terminate-instances` goes around the Auto Scaling group. Nothing deregistered the instance first, and the ALB kept routing to it until two failed checks 10 seconds apart marked it unhealthy. A 502 means the ALB got no valid response from the target.

**Fix:** none in the lab. When the Auto Scaling group removes an instance itself, it deregisters it first and the 30-second deregistration delay lets requests finish. A crash behaves like my test. That's where the health check interval, thresholds and instance count matter.

## A 403 that meant "not found"

**Symptom:** reading a file from the private instance returned `403 Forbidden` on `HeadObject`. The role allows `s3:GetObject` and the request went through the endpoint.

**Checks:** the upload just before had gone to the wrong bucket. The file didn't exist.

**Cause:** S3 answers 403 instead of 404 for a missing object when the caller lacks `s3:ListBucket`. The instance role only has get and put.

**Fix:** uploaded to the right bucket and the read worked. Related: `aws s3 cp` starts a download with a HEAD request, which has no response body, and only shows `403 Forbidden`. `aws s3api get-object` makes a GET, and its error includes "explicit deny in a resource-based policy".
