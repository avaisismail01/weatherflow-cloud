# The query layer: a table description in the Glue Data Catalog, and Athena to run SQL on it.

resource "aws_glue_catalog_database" "weather" {
  name        = "weatherflow"
  description = "Tables of the WeatherFlow data lake."
}

# Describes the Parquet files. It must match the columns written by
# glue/transform_weather.py.
resource "aws_glue_catalog_table" "weather" {
  name          = "weather"
  database_name = aws_glue_catalog_database.weather.name
  description   = "One row per city and hour."
  table_type    = "EXTERNAL_TABLE"

  # Partition projection: Athena works out the date folders by itself, so new
  # days show up at once and we don't need to pay for a Glue crawler.
  parameters = {
    "classification"                = "parquet"
    "projection.enabled"            = "true"
    "projection.date.type"          = "date"
    "projection.date.format"        = "yyyy-MM-dd"
    "projection.date.range"         = "2026-11-01,NOW"
    "projection.date.interval"      = "1"
    "projection.date.interval.unit" = "DAYS"
  }

  partition_keys {
    name = "date"
    type = "string"
  }

  storage_descriptor {
    location      = "s3://${aws_s3_bucket.data_lake.bucket}/processed/weather/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
    }

    columns {
      name = "city"
      type = "string"
    }
    columns {
      name    = "observed_at"
      type    = "timestamp"
      comment = "Time of the reading, UTC"
    }
    columns {
      name = "temperature_c"
      type = "double"
    }
    columns {
      name = "humidity_pct"
      type = "int"
    }
    columns {
      name    = "precipitation_mm_per_h"
      type    = "double"
      comment = "Rain rate, comparable between live and backfill rows"
    }
    columns {
      name = "wind_speed_kmh"
      type = "double"
    }
    columns {
      name    = "source"
      type    = "string"
      comment = "live (Lambda) or backfill"
    }
    columns {
      name = "fetched_at"
      type = "timestamp"
    }
    columns {
      name    = "observed_hour"
      type    = "timestamp"
      comment = "observed_at rounded down to the hour, UTC"
    }
  }
}

# Athena settings: where results go, and a hard limit on cost per query.
resource "aws_athena_workgroup" "weather" {
  name          = var.project_name
  force_destroy = true

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = false
    bytes_scanned_cutoff_per_query     = 104857600 # stop any query after 100 MB

    result_configuration {
      output_location = "s3://${aws_s3_bucket.data_lake.bucket}/athena-results/"

      encryption_configuration {
        encryption_option = "SSE_S3"
      }
    }
  }
}

# Every .sql file in the sql/ folder becomes a saved query in the Athena console.
resource "aws_athena_named_query" "saved" {
  for_each = fileset("${path.module}/../sql", "*.sql")

  name      = trimsuffix(each.key, ".sql")
  workgroup = aws_athena_workgroup.weather.id
  database  = aws_glue_catalog_database.weather.name
  query     = file("${path.module}/../sql/${each.key}")
}
