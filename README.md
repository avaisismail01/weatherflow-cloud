# WeatherFlow Cloud

![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC?logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/Cloud-AWS-FF9900?logo=amazonwebservices&logoColor=white)
![PySpark](https://img.shields.io/badge/Transform-PySpark-E25A1C?logo=apachespark&logoColor=white)
![Status](https://img.shields.io/badge/status-in%20progress-yellow)

A **serverless data lake on AWS** that collects hourly weather data, transforms it with PySpark and makes it queryable with SQL. All infrastructure is defined in **Terraform**.

It is the cloud version of my earlier local pipeline, [weatherflow-etl](https://github.com/avaisismail01/weatherflow-etl): same idea (Extract, Transform, Load), rebuilt with managed AWS services so it runs by itself, scales, and costs only cents per month.

## Architecture

```mermaid
flowchart LR
    A[EventBridge<br/>hourly schedule] --> B[Lambda<br/>extract from Open-Meteo API]
    B --> C[(S3 raw/<br/>JSON)]
    C --> D[Glue job<br/>PySpark, daily]
    D --> E[(S3 processed/<br/>Parquet, partitioned by date)]
    E --> F[Glue Data Catalog]
    F --> G[Athena<br/>SQL queries]
    H[CloudWatch<br/>logs + alarms] -.monitors.-> B
    H -.monitors.-> D
```

| Layer | Service | Why |
|---|---|---|
| Schedule | Amazon EventBridge | Triggers extraction every hour, no server needed |
| Extract | AWS Lambda (Python) | Pay per run; ~720 runs/month fits in the free tier |
| Storage | Amazon S3 | Cheap, durable data lake; raw data kept unchanged |
| Transform | AWS Glue (PySpark) | Cleans JSON into columnar Parquet; runs **daily** to keep DPU cost low |
| Metadata | Glue Data Catalog | Table definitions so the files can be queried |
| Query | Amazon Athena | Serverless SQL directly on S3; partitions keep scans tiny |
| Monitoring | Amazon CloudWatch | Logs and failure alarms |
| Infrastructure | Terraform | Whole stack deployed or destroyed with one command |
| CI | GitHub Actions | Checks code and Terraform on every push |

## Security and cost by design

- **No root usage:** root account locked with MFA and no access keys; daily work through an IAM user with MFA.
- **No long-lived keys on my laptop:** the CLI and Terraform authenticate with `aws login` (short-lived session).
- **Least privilege:** each pipeline component gets its own IAM role limited to the exact bucket paths and actions it needs.
- **Private, encrypted data:** S3 public access fully blocked, server-side encryption on.
- **Budget alerts:** zero-spend and $5/month AWS Budgets.
- **Cost-aware design:** Glue runs once a day instead of hourly (about 24× cheaper), Parquet + date partitions keep Athena scans to kilobytes, lifecycle rules delete old query results.

## Progress

- [x] Secure AWS account setup (MFA, IAM user, budgets) – [guide](docs/00-aws-safe-setup.md)
- [x] Terraform: S3 data lake bucket (private, encrypted, lifecycle rules)
- [x] Lambda extractor + EventBridge hourly schedule, with a least-privilege IAM role and unit tests
- [x] 30-day backfill of hourly history (2,160 readings)
- [x] Glue PySpark job: JSON → Parquet partitioned by date, daily, with its own least-privilege role
- [ ] Glue Data Catalog + Athena queries
- [ ] CloudWatch alarms
- [ ] GitHub Actions CI
- [ ] Results: sample queries and screenshots

## Project layout

```
docs/        setup guides and notes
terraform/   infrastructure as code
lambda/      extract function (Python)
scripts/     30-day backfill of past weather, run from a laptop
tests/       unit tests, no AWS needed (Spark tests need PySpark and Java)
glue/        PySpark transform job
```

## Run it yourself

Prerequisites: an AWS account, [AWS CLI v2](https://aws.amazon.com/cli/), [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.6. See the [setup guide](docs/00-aws-safe-setup.md).

```powershell
aws login
cd terraform
terraform init
terraform plan
terraform apply
```

To remove everything and stop all costs:

```powershell
terraform destroy
```
