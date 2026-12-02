# WeatherFlow Cloud

Serverless AWS data lake for hourly weather data. It moves my earlier local pipeline, [weatherflow-etl](https://github.com/avaisismail01/weatherflow-etl), to the cloud.

> Work in progress.

## Architecture

```
EventBridge (hourly)
      │
      ▼
Lambda (extract from Open-Meteo API)
      │
      ▼
S3  raw/  (JSON)
      │
      ▼
Glue PySpark job (clean + transform)
      │
      ▼
S3  processed/  (Parquet, partitioned by date)
      │
      ▼
Glue Data Catalog  ──►  Athena (SQL)
```

**Also:** Terraform for all infrastructure, GitHub Actions for CI, CloudWatch alarms, least-privilege IAM.

## Project layout

```
docs/        setup guides and notes
lambda/      extract function (coming)
glue/        PySpark job (coming)
terraform/   infrastructure as code (coming)
```

## Setup

1. [AWS safe setup: billing alert, IAM user, CLI](docs/00-aws-safe-setup.md)
