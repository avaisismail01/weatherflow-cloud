"""Tests for the extract Lambda. They use fakes, so no AWS or internet is needed.

Run from the project folder:  python -m unittest discover tests
"""

import json
import logging
import os
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).parents[1] / "lambda" / "extract_weather"))

# AWS Lambda already includes boto3. Here we replace it with a fake.
with patch.dict(sys.modules, {"boto3": MagicMock()}):
    import handler

EVENT = {"time": "2026-12-03T14:05:00Z"}


class ExtractWeatherTest(unittest.TestCase):
    def setUp(self):
        logging.disable(logging.CRITICAL)
        self.addCleanup(logging.disable, logging.NOTSET)

        self.s3 = MagicMock()
        for patcher in (
            patch.object(handler, "s3", self.s3),
            patch.dict(os.environ, {"DATA_LAKE_BUCKET": "test-bucket"}),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_key_is_partitioned_by_date_and_hour(self):
        run_time = datetime(2026, 12, 3, 4, 5, tzinfo=timezone.utc)
        self.assertEqual(
            handler.build_key("Berlin", run_time),
            "raw/weather/date=2026-12-03/hour=04/berlin.json",
        )

    def test_manual_run_without_time_uses_now(self):
        self.assertIsNotNone(handler.get_run_time({}).tzinfo)

    def test_saves_one_file_per_city_with_unchanged_response(self):
        api_response = {"current": {"temperature_2m": 5.9}}
        with patch.object(handler, "fetch_weather", return_value=api_response):
            result = handler.lambda_handler(EVENT, None)

        self.assertEqual(len(result["saved"]), len(handler.CITIES))
        first_call = self.s3.put_object.call_args_list[0].kwargs
        self.assertEqual(first_call["Bucket"], "test-bucket")
        self.assertEqual(
            first_call["Key"], "raw/weather/date=2026-12-03/hour=14/berlin.json"
        )
        body = json.loads(first_call["Body"])
        self.assertEqual(body["city"], "Berlin")
        self.assertEqual(body["response"], api_response)

    def test_one_failing_city_does_not_stop_the_others(self):
        answers = [OSError("API down"), {"current": {}}, {"current": {}}]
        with patch.object(handler, "fetch_weather", side_effect=answers):
            with self.assertRaisesRegex(RuntimeError, "Berlin"):
                handler.lambda_handler(EVENT, None)

        self.assertEqual(self.s3.put_object.call_count, 2)


if __name__ == "__main__":
    unittest.main()
