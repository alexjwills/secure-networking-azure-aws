# Test bucket for the gateway endpoint. bucket_prefix lets AWS add a unique suffix,
# so no bucket name is written in the code.
resource "aws_s3_bucket" "vpce_test" {
  bucket_prefix = "b7d-vpce-test-"
  force_destroy = true # test objects only; lets destroy empty the bucket first
  tags          = { Name = "b7d-vpce-test-tf" }
}

resource "aws_s3_bucket_public_access_block" "vpce_test" {
  bucket                  = aws_s3_bucket.vpce_test.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Objects can only be read or written through the gateway endpoint.
# Object actions only, so the bucket itself can still be managed from my laptop.
resource "aws_s3_bucket_policy" "vpce_test" {
  bucket = aws_s3_bucket.vpce_test.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyObjectAccessOutsideVpce"
      Effect    = "Deny"
      Principal = "*"
      Action    = ["s3:GetObject", "s3:PutObject"]
      Resource  = "${aws_s3_bucket.vpce_test.arn}/*"
      Condition = {
        StringNotEquals = {
          "aws:SourceVpce" = aws_vpc_endpoint.s3.id
        }
      }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.vpce_test]
}