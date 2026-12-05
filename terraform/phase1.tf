# Phase 1 - Securing Data in Amazon S3
#
# Run as the voclabs role. The IAM users paulo and sofia must already exist.
#
#   terraform apply -var="unique_id=<UNIQUE_ID>" -var="random_suffix=<RANDOM_NUMBER>" -var="customers_version=1"
#   terraform apply -var="unique_id=<UNIQUE_ID>" -var="random_suffix=<RANDOM_NUMBER>" -var="customers_version=2"
#
# The two applies create two object versions of customers.csv.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

variable "unique_id" {
  type        = string
  description = "Suffix of the pre-existing buckets (<UNIQUE_ID>)"
}

variable "random_suffix" {
  type        = string
  description = "Any random number for the Athena results bucket"
}

variable "customers_version" {
  type        = number
  default     = 1
  description = "1 uploads two data rows, 2 uploads four"

  validation {
    condition     = contains([1, 2], var.customers_version)
    error_message = "customers_version must be 1 or 2."
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id       = data.aws_caller_identity.current.account_id
  data_bucket      = "data-bucket-${var.unique_id}"
  log_bucket       = "s3-objects-access-log-${var.unique_id}"
  inventory_bucket = "s3-inventory-${var.unique_id}"
  athena_bucket    = "athena-results-${var.random_suffix}"

  approved_arns = [
    "arn:aws:iam::${local.account_id}:role/voclabs",
    "arn:aws:iam::${local.account_id}:user/paulo",
    "arn:aws:iam::${local.account_id}:user/sofia",
  ]

  customers_base = [
    "CustomerID,First Name,Last Name,Join Date,Street Address,City,State,Phone",
    "1,Alejandro,Rosalez,12/12/2013,123 Main St.,Any Town,MD,301-555-0158",
    "2,Jane,Doe,10/5/2014,456 State St.,Anywhere,WA,360-555-0163",
  ]

  customers_added = [
    "3,John,Stiles,9/20/2016,1980 8th St.,Nowhere,NY,914-555-0122",
    "4,Li,Juan,6/29/2011,1323 22nd Ave.,Anytown,NY,914-555-0149",
  ]

  customers_rows = var.customers_version == 2 ? concat(local.customers_base, local.customers_added) : local.customers_base

  log_columns = [
    "bucketowner", "bucket_name", "requestdatetime", "remoteip", "requester",
    "requestid", "operation", "key", "request_uri", "httpstatus", "errorcode",
    "bytessent", "objectsize", "totaltime", "turnaroundtime", "referrer",
    "useragent", "versionid", "hostid", "sigv", "ciphersuite", "authtype",
    "endpoint", "tlsversion", "accesspointarn", "aclrequired", "sourceregion",
  ]
}

# ---------- Pre-existing buckets ----------
data "aws_s3_bucket" "access_log" {
  bucket = local.log_bucket
}

data "aws_s3_bucket" "inventory" {
  bucket = local.inventory_bucket
}

# ---------- Task 1.1: data-bucket ----------
resource "aws_s3_bucket" "data" {
  bucket = local.data_bucket
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "myfile" {
  bucket       = aws_s3_bucket.data.id
  key          = "myfile.txt"
  content      = "hello world"
  content_type = "text/plain"
}

resource "aws_s3_bucket_policy" "data" {
  bucket = aws_s3_bucket.data.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowApprovedPrincipals"
        Effect    = "Allow"
        Principal = { AWS = local.approved_arns }
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
      },
      {
        Sid       = "DenyEveryoneElse"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
        Condition = { ArnNotEquals = { "aws:PrincipalArn" = local.approved_arns } }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.data]

  lifecycle {
    # Stops an operator outside the approved list from locking themselves out.
    precondition {
      condition     = can(regex(":assumed-role/voclabs/|:user/(paulo|sofia)$", data.aws_caller_identity.current.arn))
      error_message = "Run Terraform as voclabs, paulo or sofia, otherwise the Deny statement locks you out."
    }
  }
}

# ---------- Task 1.2: versioning and server access logging ----------
resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id

  versioning_configuration {
    status = "Enabled"
  }
}

# The pre-provisioned log bucket must already allow logging.s3.amazonaws.com to s3:PutObject.
resource "aws_s3_bucket_logging" "data" {
  bucket        = aws_s3_bucket.data.id
  target_bucket = data.aws_s3_bucket.access_log.id
  target_prefix = "data-bucket/"
}

# ---------- Task 1.3: S3 Inventory ----------
# The destination bucket policy must allow s3.amazonaws.com to write reports.
resource "aws_s3_bucket_inventory" "data" {
  bucket                   = aws_s3_bucket.data.id
  name                     = "Inventory"
  included_object_versions = "All"
  enabled                  = true

  schedule {
    frequency = "Daily"
  }

  destination {
    bucket {
      bucket_arn = data.aws_s3_bucket.inventory.arn
      format     = "Parquet"
      account_id = local.account_id
    }
  }

  optional_fields = [
    "Size",
    "LastModifiedDate",
    "IsMultipartUploaded",
    "ReplicationStatus",
    "EncryptionStatus",
    "BucketKeyStatus",
    "LifecycleExpirationDate",
  ]
}

# ---------- Task 1.4: versioned test object ----------
# The paulo and mary access tests remain manual GUI steps.
resource "aws_s3_object" "customers" {
  bucket       = aws_s3_bucket.data.id
  key          = "customers.csv"
  content      = "${join("\n", local.customers_rows)}\n"
  content_type = "text/csv"

  depends_on = [aws_s3_bucket_versioning.data]
}

# ---------- Task 1.5: Athena ----------
resource "aws_s3_bucket" "athena_results" {
  bucket = local.athena_bucket
}

resource "aws_athena_workgroup" "log_analysis" {
  name = "s3-access-log-analysis"

  configuration {
    result_configuration {
      output_location = "s3://${aws_s3_bucket.athena_results.bucket}/"
    }
  }
}

# Assumes the Glue database "default" already exists in this account.
resource "aws_glue_catalog_table" "bucket_logs" {
  name          = "bucket_logs"
  database_name = "default"
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    EXTERNAL = "TRUE"
  }

  storage_descriptor {
    location      = "s3://${local.log_bucket}/data-bucket/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.serde2.RegexSerDe"
      parameters = {
        "input.regex" = "([^ ]*) ([^ ]*) \\[(.*?)\\] ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) (\"[^\"]*\"|-) (-|[0-9]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) (\"[^\"]*\"|-) ([^ ]*)(?: ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*))?.*$"
      }
    }

    dynamic "columns" {
      for_each = local.log_columns
      content {
        name = columns.value
        type = contains(["bytessent", "objectsize"], columns.value) ? "bigint" : "string"
      }
    }
  }
}

resource "aws_athena_named_query" "iam_access_audit" {
  name      = "iam-user-access-audit"
  workgroup = aws_athena_workgroup.log_analysis.id
  database  = "default"
  query     = <<-SQL
    SELECT requester, operation, key, httpstatus
    FROM "default"."bucket_logs"
    WHERE requester LIKE 'arn:aws:iam%';
  SQL
}
