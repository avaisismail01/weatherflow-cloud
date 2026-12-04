# WeatherFlow Cloud

[![CI](https://github.com/avaisismail01/weatherflow-cloud/actions/workflows/ci.yml/badge.svg)](https://github.com/avaisismail01/weatherflow-cloud/actions/workflows/ci.yml)
![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC?logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/Cloud-AWS-FF9900?logo=amazonwebservices&logoColor=white)
![PySpark](https://img.shields.io/badge/Transform-PySpark-E25A1C?logo=apachespark&logoColor=white)
![Status](https://img.shields.io/badge/status-running%20in%20AWS-brightgreen)

A **serverless data lake on AWS** that collects weather data every hour, cleans it with PySpark once a day, and makes it queryable with SQL. All infrastructure is defined in **Terraform**, tested in **GitHub Actions**, and watched by **email alerts**.

It is the cloud version of my earlier local pipeline, [weatherflow-etl](https://github.com/avaisismail01/weatherflow-etl): the same Extract, Transform, Load idea, rebuilt with managed AWS services so it runs on its own and costs well under a dollar a month.

## Architecture

![WeatherFlow Cloud architecture: EventBridge triggers a Lambda every hour that saves raw JSON to S3; a daily Glue PySpark job writes partitioned Parquet that Athena queries; CloudWatch alarms and an EventBridge rule send email alerts through SNS](docs/images/architecture.png)

<details>
<summary>Text version of the diagram</summary>

```mermaid
flowchart LR
    A[EventBridge<br/>every hour] --> B[Lambda<br/>extract from Open-Meteo API]
    K[Backfill script<br/>30 days of history] -.one-off.-> C
    B --> C[(S3 raw/<br/>JSON, unchanged)]
    C --> D[Glue job<br/>PySpark, daily]
    D --> E[(S3 processed/<br/>Parquet, partitioned by date)]
    E --> F[Glue Data Catalog]
    F --> G[Athena<br/>SQL queries]
    B -.errors or no runs.-> H[CloudWatch alarms]
    D -.failed run.-> I[EventBridge rule]
    H --> J[SNS email alert]
    I --> J
```

</details>

| Layer | Service | Why |
|---|---|---|
| Schedule | Amazon EventBridge | Triggers extraction every hour, no server needed |
| Extract | AWS Lambda (Python) | Pay per run; ~720 one-second runs a month fit in the free tier |
| Storage | Amazon S3 | Cheap, durable data lake; raw data kept unchanged |
| Transform | AWS Glue (PySpark) | Cleans JSON into columnar Parquet; runs **daily** to keep DPU cost low |
| Metadata | Glue Data Catalog | Table definition with partition projection, so no crawler is needed |
| Query | Amazon Athena | Serverless SQL directly on S3; partitions keep scans tiny |
| Monitoring | CloudWatch, EventBridge, SNS | Emails me if the Lambda fails or stops running, or if the Glue job fails |
| Infrastructure | Terraform | Whole stack deployed or destroyed with one command |
| CI | GitHub Actions | Runs all tests (including PySpark) and Terraform checks on every push |

## How it works

1. **Extract (hourly).** The Lambda fetches current weather for Berlin, Munich and Nuremberg and writes one JSON file per city to `raw/weather/date=YYYY-MM-DD/hour=HH/`. The file name depends only on the city and the scheduled hour, so a retry overwrites the file instead of creating a duplicate. If one city fails, the others are still saved and the run is marked as failed.
2. **Backfill (one-off).** A script loads the last 30 complete days of hourly history, with retries for dropped connections.
3. **Transform (daily, 00:30 UTC).** The Glue job reads both raw formats, then:
   - flattens nested JSON into rows,
   - drops missing or impossible values,
   - keeps one row per city and hour (the newest),
   - converts rain to **mm per hour**, because live readings cover 15 minutes and history covers a full hour,
   - writes Parquet partitioned by date.
![The Glue job turns two raw JSON formats into one clean table in four steps: flatten, validate, deduplicate and convert rain to mm per hour](docs/images/data_transformation.png)

4. **Query.** Athena reads the Parquet files in S3 through a Data Catalog table. Three [saved queries](sql/) are deployed by Terraform.

## Security and cost by design

- **No root usage:** root account locked with MFA and no access keys; daily work through an IAM user with MFA.
- **No long-lived keys on my laptop:** the CLI and Terraform authenticate with `aws login` (short-lived session).
- **Least privilege:** the Lambda may only *write* under `raw/` and to its own logs. The Glue job may read `raw/` and its script, and write only under `processed/`.
- **Private, encrypted data:** S3 public access fully blocked, server-side encryption on.
- **No secrets in Git:** Terraform state and `terraform.tfvars` (my alert email) are ignored; the repo has an [example file](terraform/example.tfvars).
- **Cost guards:** budget alerts at $0 and $5 a month; Glue limited to 2 workers, a 10-minute timeout and no retries; Athena stops any query above 100 MB; old query results and logs are deleted automatically.
- **Cost-aware design:** Glue runs once a day instead of hourly (about 24× cheaper); Parquet and date partitions keep Athena scans to kilobytes. Estimated running cost: **under $1 a month**.

![Access matrix: the Lambda may only write to raw/ and its logs, the Glue job reads raw/ and scripts/ and writes processed/, alarms may only publish to SNS, and the public is blocked](docs/images/security_least_privilege.png)

## Results

First full run on 3 December 2026: 30 days of backfilled history plus the first live readings.

| City | Readings | Avg °C | Min °C | Max °C | Avg humidity % | Max wind km/h |
|---|---|---|---|---|---|---|
| Munich | 721 | 4.0 | -3.1 | 13.9 | 84 | 31.0 |
| Nuremberg | 721 | 4.0 | -5.5 | 14.5 | 81 | 24.0 |
| Berlin | 721 | 3.6 | -4.9 | 11.9 | 80 | 28.6 |

![Athena query editor showing the city summary query and its three result rows](docs/images/athena_city_summary.png)

- [city_summary.sql](sql/city_summary.sql) scanned only **28 KB**.
- A Glue run takes about 90 seconds on 2 workers and costs about **$0.02**.

A month of the cleaned data, queried with Athena (daily average temperature, 24 hourly readings per city per day):

![Line chart of daily average temperature in Berlin, Munich and Nuremberg from 4 November to 3 December 2026, falling from around 10 °C in mid-November to just below freezing at the end of the month](docs/images/daily_temperature_30_days.png)

After the first full day of running on its own:

- The Lambda collected **34 hours in a row** with no gaps or errors, and the scheduled Glue run succeeded.
- [data_quality.sql](sql/data_quality.sql) shows **0 duplicate rows** on every day and **0 missing hours** on every complete day, even though backfilled and live data overlap.
- The alerts were tested by making the Glue job fail on purpose; the email arrived.

## Challenges and what I learned

- **Two sources, same column name, different meaning.** Live readings report rain over the last 15 minutes, history over a full hour. Merging them as-is would have made daily totals wrong, so the job converts both to mm per hour using the API's `interval` field.
- **Networks fail.** My first backfill died on a dropped connection, so I added retries with a growing wait and a test for it.
- **A silent pipeline produces no errors.** Besides an error alarm, I added an alarm that fires when the Lambda has *not run* for 3 hours.
- **Test your alerts.** I made the Glue job fail on purpose to prove the whole chain (job, EventBridge, SNS, email) works.
- **Clicking is error-prone.** During setup I attached `AdministratorAccess-Amplify` instead of `AdministratorAccess`. Keeping everything else in Terraform makes changes reviewable.
- **No Java on my laptop, so Spark tests run in CI.** GitHub Actions uses the same Python and Spark versions as Glue 5.0.

## What I would add next

- Remote Terraform state in S3 with locking, for working in a team.
- Incremental processing (only new files) once the data grows.
- The list of cities in a config file instead of in code.
- A small dashboard on top of Athena.

## Project layout

```
.github/     CI workflow
docs/        setup guide and screenshots
glue/        PySpark transform job
lambda/      extract function (Python)
scripts/     30-day backfill of past weather, run from a laptop
sql/         Athena queries, deployed as saved queries
terraform/   infrastructure as code
tests/       unit tests, no AWS needed (Spark tests need PySpark and Java)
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

AWS then emails you a link to confirm the alert subscription. To load history, run `python scripts/backfill.py` and upload `data/weather_backfill` to `raw/weather_backfill/` in the bucket.

Run the tests:

```powershell
python -m unittest discover tests
```

To remove everything and stop all costs:

```powershell
terraform destroy
```
