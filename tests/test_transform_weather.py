"""Tests for the Glue PySpark job. Skipped when PySpark or Java is not installed."""

import json
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1] / "glue"))

try:
    import pyspark  # noqa: F401

    HAS_SPARK = bool(shutil.which("java") or os.environ.get("JAVA_HOME"))
except ImportError:
    HAS_SPARK = False


def live_file(temperature=5.0, time="2026-12-03T10:15", fetched_at="2026-12-03T10:20:00+00:00"):
    return {
        "city": "Berlin",
        "fetched_at": fetched_at,
        "response": {
            "current": {
                "time": time,
                "interval": 900,
                "temperature_2m": temperature,
                "relative_humidity_2m": 90,
                "precipitation": 0.5,
                "wind_speed_10m": 6.4,
            }
        },
    }


def backfill_file():
    return {
        "city": "Berlin",
        "fetched_at": "2026-12-03T09:00:00+00:00",
        "response": {
            "hourly": {
                "time": ["2026-12-02T22:00", "2026-12-02T23:00"],
                "temperature_2m": [3.0, 2.5],
                "relative_humidity_2m": [80, 82],
                "precipitation": [0.5, 0.0],
                "wind_speed_10m": [5.0, 4.0],
            }
        },
    }


@unittest.skipUnless(HAS_SPARK, "PySpark and Java are needed")
class TransformWeatherTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from pyspark.sql import SparkSession

        cls.spark = (
            SparkSession.builder.master("local[1]")
            .config("spark.sql.session.timeZone", "UTC")
            .config("spark.sql.shuffle.partitions", "1")
            .getOrCreate()
        )
        cls.addClassCleanup(cls.spark.stop)

    def read(self, records, schema):
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder, ignore_errors=True)
        for number, record in enumerate(records):
            Path(folder, f"{number}.json").write_text(json.dumps(record))
        return self.spark.read.schema(schema).json(folder)

    def clean_live(self, *records):
        import transform_weather as job

        return job.clean(job.flatten_live(self.read(records, job.LIVE_SCHEMA))).collect()

    def test_live_file_becomes_one_clean_row(self):
        (row,) = self.clean_live(live_file())
        self.assertEqual(row.date, "2026-12-03")
        self.assertEqual(row.temperature_c, 5.0)
        self.assertEqual(row.humidity_pct, 90)
        self.assertEqual(row.observed_hour.hour, 10)
        # 0.5 mm in 15 minutes is 2 mm per hour
        self.assertEqual(row.precipitation_mm_per_h, 2.0)

    def test_backfill_file_becomes_one_row_per_hour(self):
        import transform_weather as job

        raw = self.read([backfill_file()], job.BACKFILL_SCHEMA)
        rows = job.clean(job.flatten_backfill(raw)).orderBy("observed_hour").collect()
        self.assertEqual([r.temperature_c for r in rows], [3.0, 2.5])
        self.assertEqual(rows[0].precipitation_mm_per_h, 0.5)

    def test_duplicate_hour_keeps_the_newest(self):
        (row,) = self.clean_live(
            live_file(temperature=5.0, fetched_at="2026-12-03T10:20:00+00:00"),
            live_file(temperature=6.0, fetched_at="2026-12-03T10:40:00+00:00"),
        )
        self.assertEqual(row.temperature_c, 6.0)

    def test_impossible_and_missing_values_are_dropped(self):
        rows = self.clean_live(live_file(temperature=99.0), live_file(temperature=None))
        self.assertEqual(rows, [])


if __name__ == "__main__":
    unittest.main()
