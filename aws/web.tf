# Web tier: ALB in the public subnets, Auto Scaling group in the private subnets.
# Behind web_enabled because the ALB bills hourly.

resource "aws_security_group" "alb" {
  count       = var.web_enabled ? 1 : 0
  name        = "alb-web-tf"
  description = "ALB: HTTP in from my IP only"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "alb-web-tf" }
}

resource "aws_security_group" "web_instance" {
  count       = var.web_enabled ? 1 : 0
  name        = "web-instance-tf"
  description = "Web instances: HTTP in from the ALB only, no outbound"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "web-instance-tf" }
}

# Only my IP reaches the ALB; the IP comes from TF_VAR_my_ip, never a file.
resource "aws_vpc_security_group_ingress_rule" "alb_http_from_me" {
  count             = var.web_enabled ? 1 : 0
  security_group_id = aws_security_group.alb[0].id
  cidr_ipv4         = var.my_ip
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

# The ALB opens new connections to the instances, for requests and health checks alike.
resource "aws_vpc_security_group_egress_rule" "alb_to_web" {
  count                        = var.web_enabled ? 1 : 0
  security_group_id            = aws_security_group.alb[0].id
  referenced_security_group_id = aws_security_group.web_instance[0].id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_ingress_rule" "web_from_alb" {
  count                        = var.web_enabled ? 1 : 0
  security_group_id            = aws_security_group.web_instance[0].id
  referenced_security_group_id = aws_security_group.alb[0].id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

locals {
  # Runs once at first boot. Serves a page with python3 (already on AL2023), so nothing is downloaded.
  web_user_data = <<-EOT
    #!/bin/bash
    mkdir -p /var/www
    echo "hello from $(hostname)" > /var/www/index.html
    cat > /etc/systemd/system/web.service <<'UNIT'
    [Unit]
    Description=Simple web page
    After=network-online.target

    [Service]
    WorkingDirectory=/var/www
    ExecStart=/usr/bin/python3 -m http.server 80
    Restart=always

    [Install]
    WantedBy=multi-user.target
    UNIT
    systemctl daemon-reload
    systemctl enable --now web.service
  EOT
}

resource "aws_launch_template" "web" {
  count         = var.web_enabled ? 1 : 0
  name          = "lt-web-tf"
  image_id      = data.aws_ami.al2023.id
  instance_type = "t3.micro"
  user_data     = base64encode(local.web_user_data)

  # No instance profile: these instances never call AWS, so they get no role at all.
  vpc_security_group_ids = [aws_security_group.web_instance[0].id]

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      encrypted = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "web-asg-tf" }
  }
}

# Where the ALB sends traffic, and how it decides an instance is healthy.
# The ASG registers its instances here itself.
resource "aws_lb_target_group" "web" {
  count    = var.web_enabled ? 1 : 0
  name     = "tg-web-tf"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  # Short interval and thresholds so the failover test doesn't take minutes.
  health_check {
    path                = "/"
    interval            = 10
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  deregistration_delay = 30
}

resource "aws_lb" "web" {
  count              = var.web_enabled ? 1 : 0
  name               = "alb-web-tf"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb[0].id]
  subnets            = aws_subnet.public[*].id
}

resource "aws_lb_listener" "http" {
  count             = var.web_enabled ? 1 : 0
  load_balancer_arn = aws_lb.web[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web[0].arn
  }
}

resource "aws_autoscaling_group" "web" {
  count               = var.web_enabled ? 1 : 0
  name                = "asg-web-tf"
  min_size            = 2
  max_size            = 2
  desired_capacity    = 2
  vpc_zone_identifier = aws_subnet.private[*].id
  target_group_arns   = [aws_lb_target_group.web[0].arn]

  # Replace instances the ALB marks unhealthy, not only ones EC2 reports as failed.
  health_check_type         = "ELB"
  health_check_grace_period = 120

  launch_template {
    id      = aws_launch_template.web[0].id
    version = aws_launch_template.web[0].latest_version
  }
}

output "web_url" {
  value = var.web_enabled ? "http://${aws_lb.web[0].dns_name}" : null
}