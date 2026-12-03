"""Transform step: turn raw weather JSON into one clean, partitioned Parquet table.

Runs once a day as an AWS Glue job. It combines two kinds of raw files:
    raw/weather/            one moment per file   (hourly Lambda)
    raw/weather_backfill/   many hours per file   (backfill script)

Result: one row per city and hour, in processed/weather/date=YYYY-MM-DD/

Every run reads all raw data and rewrites the result, so running it twice
gives the same table, not duplicates. That is fine for data this small.
"""

import sys

from pyspark.sql import SparkSession, Window
from pyspark.sql import functions as F
from pyspark.sql.types import (
    ArrayType,
    DoubleType,
    IntegerType,
    StringType,
    StructField,
    StructType,
)

MEASUREMENTS = [
    "temperature_2m",
    "relative_humidity_2m",
    "precipitation",
    "wind_speed_10m",
]


def raw_schema(block):
    """The shape of a raw file. `block` is the "current" or "hourly" part.

    Spelling it out is safer than letting Spark guess the types.
    """
    return StructType(
        [
            StructField("city", StringType()),
            StructField("fetched_at", StringType()),
            StructField("response", StructType([block])),
        ]
    )


LIVE_SCHEMA = raw_schema(
    StructField(
        "current",
        StructType(
            [StructField("time", StringType()), StructField("interval", IntegerType())]
            + [StructField(name, DoubleType()) for name in MEASUREMENTS]
        ),
    )
)

BACKFILL_SCHEMA = raw_schema(
    StructField(
        "hourly",
        StructType(
            [StructField("time", ArrayType(StringType()))]
            + [StructField(name, ArrayType(DoubleType())) for name in MEASUREMENTS]
        ),
    )
)


def flatten_live(raw):
    """Lambda files: one reading per file."""
    return raw.select(
        "city",
        "fetched_at",
        F.lit("live").alias("source"),
        F.col("response.current.interval").alias("interval_seconds"),
        F.col("response.current.time").alias("time"),
        *[F.col(f"response.current.{name}").alias(name) for name in MEASUREMENTS],
    )


def flatten_backfill(raw):
    """Backfill files: lists of hours. Zip the lists, then make one row per hour."""
    columns = ["time"] + MEASUREMENTS
    zipped = F.arrays_zip(*[F.col(f"response.hourly.{c}").alias(c) for c in columns])
    return raw.select("city", "fetched_at", F.explode(zipped).alias("hour")).select(
        "city",
        "fetched_at",
        F.lit("backfill").alias("source"),
        F.lit(3600).alias("interval_seconds"),
        *[F.col(f"hour.{c}").alias(c) for c in columns],
    )


def clean(readings):
    """Fix types and names, drop impossible readings, keep one row per city and hour."""
    typed = readings.select(
        "city",
        # Open-Meteo sends UTC times such as 2026-12-03T10:15
        F.to_timestamp("time", "yyyy-MM-dd'T'HH:mm").alias("observed_at"),
        F.col("temperature_2m").alias("temperature_c"),
        F.col("relative_humidity_2m").cast("int").alias("humidity_pct"),
        # Live files hold the rain of the last 15 minutes, backfill files the rain
        # of a full hour. Converting both to mm per hour makes them comparable.
        F.round(F.col("precipitation") * 3600 / F.col("interval_seconds"), 2).alias(
            "precipitation_mm_per_h"
        ),
        F.col("wind_speed_10m").alias("wind_speed_kmh"),
        "source",
        F.to_timestamp("fetched_at").alias("fetched_at"),
    ).withColumn("observed_hour", F.date_trunc("hour", "observed_at"))

    # Same checks as weatherflow-etl. Empty values fail them too.
    valid = typed.where(
        F.col("city").isNotNull()
        & F.col("observed_at").isNotNull()
        & F.col("temperature_c").between(-90, 60)
        & F.col("humidity_pct").between(0, 100)
    )

    # If an hour was collected twice, keep the version fetched last.
    newest_first = Window.partitionBy("city", "observed_hour").orderBy(
        F.col("fetched_at").desc(), F.col("observed_at").desc()
    )
    return (
        valid.withColumn("position", F.row_number().over(newest_first))
        .where("position = 1")
        .drop("position")
        .withColumn("date", F.date_format("observed_hour", "yyyy-MM-dd"))
    )


def main():
    # Only exists inside AWS Glue, so it is imported here and not at the top.
    from awsglue.utils import getResolvedOptions

    args = getResolvedOptions(sys.argv, ["DATA_LAKE_BUCKET"])
    lake = f"s3://{args['DATA_LAKE_BUCKET']}"

    spark = SparkSession.builder.appName("transform-weather").getOrCreate()
    spark.conf.set("spark.sql.session.timeZone", "UTC")
    # Replace only the dates being written, never the whole table at once.
    spark.conf.set("spark.sql.sources.partitionOverwriteMode", "dynamic")

    def read(folder, schema):
        return (
            spark.read.schema(schema)
            .option("recursiveFileLookup", "true")
            .option("mode", "FAILFAST")  # stop on broken JSON instead of hiding it
            .json(f"{lake}/raw/{folder}/")
        )

    live = flatten_live(read("weather", LIVE_SCHEMA))
    backfill = flatten_backfill(read("weather_backfill", BACKFILL_SCHEMA))
    readings = live.unionByName(backfill).cache()
    result = clean(readings).cache()

    rows_in, rows_out = readings.count(), result.count()
    print(f"Raw readings: {rows_in}, clean rows: {rows_out}")
    if rows_out == 0:
        raise RuntimeError("No valid rows, so nothing was written.")

    # One small file per date.
    (
        result.repartition(1)
        .sortWithinPartitions("date", "city", "observed_hour")
        .write.mode("overwrite")
        .partitionBy("date")
        .parquet(f"{lake}/processed/weather/")
    )
    print("Parquet written to processed/weather/")


if __name__ == "__main__":
    main()
