variable "dr_bucket_name" {
  description = "S3 Bucket for Raspberry Pi Offsite Disaster Recovery Snapshots"
  type        = string
}

resource "aws_s3_bucket" "homelab_dr_backups" {
  bucket = var.dr_bucket_name

  tags = {
    Project     = "Pi-Edge-Homelab"
    Environment = "Production-DR"
    ManagedBy   = "Terraform"
  }
}

resource "aws_s3_bucket_versioning" "homelab_dr_versioning" {
  bucket = aws_s3_bucket.homelab_dr_backups.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "homelab_dr_encryption" {
  bucket = aws_s3_bucket.homelab_dr_backups.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "homelab_dr_private" {
  bucket                  = aws_s3_bucket.homelab_dr_backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "homelab_dr_lifecycle" {
  bucket = aws_s3_bucket.homelab_dr_backups.id

  rule {
    id     = "pi-backup-glacier-tiering"
    status = "Enabled"

    filter {
      prefix = ""
    }

    # After 7 days (when local NAS prunes its copy), move S3 copy to Standard-IA
    transition {
      days          = 7
      storage_class = "STANDARD_IA"
    }

    # After 30 days, archive to low-cost S3 Glacier Flexible Retrieval
    transition {
      days          = 30
      storage_class = "GLACIER"
    }

    # Expire old snapshots after 90 days
    expiration {
      days = 90
    }
  }
}

output "bucket_arn" {
  value = aws_s3_bucket.homelab_dr_backups.arn
}
