# Securing a Financial Workload on AWS: S3, VPC, KMS & Security Monitoring

A hands-on cloud security project that protects customer PII for **AnyCompany Financial**, a fictional bank, using defense in depth and least privilege. Region: `us-east-1`.

![Project overview](images/cover.png)

## Architecture

![Architecture topology](images/topology.png)

## Phases

| Phase | Domain | What was implemented |
|---|---|---|
| 1 | Data Protection (S3) | Bucket policy with explicit Allow / Deny, versioning, server access logging, S3 Inventory, Athena queries |
| 2 | Network Security (VPC) | VPC Flow Logs, route tables, security groups, network ACL, AWS Network Firewall with stateful rules |
| 3 | Encryption (KMS) | Customer managed key with rotation, SSE-KMS, encrypted EBS volume, envelope encryption with OpenSSL, AWS Secrets Manager |
| 4 | Monitoring & Compliance | CloudTrail, CloudWatch Logs metric filter and alarm, SNS email alerts, AWS Config with Systems Manager Automation (manual remediation) |

## Network Firewall rules

| Rule | Protocol | Destination port | Action |
|---|---|---|---|
| Block alternate web port | TCP | 8080 | Drop |
| Allow HTTP | TCP | 80 | Pass |
| Allow SSH | TCP | 22 | Pass |
| Allow HTTPS | TCP | 443 | Pass |

## Key takeaways

- Access to a bucket and access to its encryption key are separate controls.
- Security groups are stateful, network ACLs are stateless, and either one can block traffic.
- Logs become useful when they trigger alerts and action.

## Repository contents

| Path | Description |
|---|---|
| `images/` | Project overview and architecture topology |
| `terraform/phase1.tf` | Terraform version of Phase 1. Passes `terraform fmt -check`; `validate`, `plan` and `apply` have not been run. |

## Author

Yousef Hosseny
