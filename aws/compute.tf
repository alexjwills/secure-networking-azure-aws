resource "aws_iam_role" "ssm_instance" {
  name = "ec2-ssm-instance-tf"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ssm_instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Lets the test instance read and write objects in the gateway endpoint test bucket only.
resource "aws_iam_role_policy" "ssm_instance_s3_test" {
  name = "s3-vpce-test-objects"
  role = aws_iam_role.ssm_instance.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject"]
      Resource = "${aws_s3_bucket.vpce_test.arn}/*"
    }]
  })
}

resource "aws_iam_instance_profile" "ssm_instance" {
  name = "ec2-ssm-instance-tf"
  role = aws_iam_role.ssm_instance.name
}

resource "aws_security_group" "ssm_instance" {
  name        = "ssm-instance-tf"
  description = "Test instance: no inbound rules, HTTPS out"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "ssm-instance-tf" }
}

resource "aws_vpc_security_group_egress_rule" "instance_https" {
  security_group_id = aws_security_group.ssm_instance.id
  description       = "HTTPS out: SSM endpoints now, the internet only if NAT is on"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "endpoints" {
  name        = "vpc-endpoints-tf"
  description = "Interface endpoints: HTTPS from the test instance only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "vpc-endpoints-tf" }
}

resource "aws_vpc_security_group_ingress_rule" "endpoints_https" {
  security_group_id            = aws_security_group.endpoints.id
  description                  = "HTTPS from the test instance"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.ssm_instance.id
}

resource "aws_vpc_endpoint" "ssm" {
  for_each = var.compute_enabled ? toset(["ssm", "ssmmessages", "ec2messages"]) : toset([])

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.eu-west-2.${each.value}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private[0].id]
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true

  tags = { Name = "vpce-${each.value}-tf" }
}

# Latest Amazon Linux 2023 image, which already includes the SSM agent
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_instance" "test" {
  count = var.compute_enabled ? 1 : 0

  ami                         = data.aws_ami.al2023.id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private[count.index].id
  vpc_security_group_ids      = [aws_security_group.ssm_instance.id]
  iam_instance_profile        = aws_iam_instance_profile.ssm_instance.name
  associate_public_ip_address = false

  # IMDSv2 only: metadata needs a session token, which blocks SSRF credential theft
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    encrypted = true
  }

  tags = { Name = "ssm-test-tf" }
}