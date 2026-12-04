# WeatherFlow Cloud

[![CI](https://github.com/avaisismail01/weatherflow-cloud/actions/workflows/ci.yml/badge.svg)](https://github.com/avaisismail01/weatherflow-cloud/actions/workflows/ci.yml)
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
| Monitoring | CloudWatch, EventBridge, SNS | Emails me if the Lambda fails or stops running, or if the Glue job fails |
| Infrastructure | Terraform | Whole stack deployed or destroyed with one command |
| CI | GitHub Actions | Checks code and Terraform on every push |

## Security and cost by design

- **No root usage:** root account locked with MFA and no access keys; daily work through an IAM user with MFA.
- **No long-lived keys on my laptop:** the CLI and Terraform authenticate with `aws login` (short-lived session).
- **Least privilege:** each pipeline component gets its own IAM role limited to the exact bucket paths and actions it needs.
- **Private, encrypted data:** S3 public access fully blocked, server-side encryption on.
- **Budget alerts:** zero-spend and $5/month AWS Budgets.
- **Cost-aware design:** Glue runs once a day instead of hourly (about 24× cheaper), Parquet + date partitions keep Athena scans to kilobytes, lifecycle rules delete old query results.

## Results so far

First full run on 3 December 2026: 30 days of backfilled history plus the first live readings.

| City | Readings | Avg °C | Min °C | Max °C | Avg humidity % | Max wind km/h |
|---|---|---|---|---|---|---|
| Munich | 721 | 4.0 | -3.1 | 13.9 | 84 | 31.0 |
| Nuremberg | 721 | 4.0 | -5.5 | 14.5 | 81 | 24.0 |
| Berlin | 721 | 3.6 | -4.9 | 11.9 | 80 | 28.6 |

![Athena query editor showing the city summary query and its three result rows](docs/images/athena_city_summary.png)

- Query: [city_summary.sql](sql/city_summary.sql), which scanned only **28 KB**
- Data quality: [data_quality.sql](sql/data_quality.sql) found **0 duplicates** and **0 missing hours** across the 30 backfilled days
- Glue run: 94 seconds on 2 workers, about **$0.02**

## Progress

- [x] Secure AWS account setup (MFA, IAM user, budgets) – [guide](docs/00-aws-safe-setup.md)
- [x] Terraform: S3 data lake bucket (private, encrypted, lifecycle rules)
- [x] Lambda extractor + EventBridge hourly schedule, with a least-privilege IAM role and unit tests
- [x] 30-day backfill of hourly history (2,160 readings)
- [x] Glue PySpark job: JSON → Parquet partitioned by date, daily, with its own least-privilege role
- [x] Glue Data Catalog table (partition projection, no crawler) + Athena queries
- [x] Email alerts for failed or missing runs, tested by making the Glue job fail on purpose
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
sql/         Athena queries, deployed as saved queries
```

## Run it yourself

Prerequisites: an AWS account, [AWS CLI v2](https://aws.amazon.com/cli/), [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.6. See the [setup guide](docs/00-aws-safe-setup.md).

```powershell
aws login
cd terraform
Copy-Item example.tfvars terraform.tfvars   # then put your own email in it
terraform init
terraform plan
terraform apply
```

AWS then emails you a link to confirm the alert subscription.

To remove everything and stop all costs:

```powershell
terraform destroy
```
