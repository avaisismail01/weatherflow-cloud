"""Tests for the backfill script. No AWS or internet needed."""

import sys
import unittest
from datetime import date
from pathlib import Path
from unittest.mock import MagicMock, patch

ROOT = Path(__file__).parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(ROOT / "lambda" / "extract_weather"))

import backfill

with patch.dict(sys.modules, {"boto3": MagicMock()}):
    import handler


class BackfillTest(unittest.TestCase):
    def test_range_is_30_complete_days_without_today(self):
        start, end = backfill.date_range(date(2026, 12, 3))
        self.assertEqual((start, end), (date(2026, 11, 3), date(2026, 12, 2)))
        self.assertEqual((end - start).days + 1, 30)

    def test_dropped_connection_is_retried(self):
        good = MagicMock()
        good.__enter__.return_value.read.return_value = b'{"ok": true}'
        with (
            patch.object(backfill, "urlopen", side_effect=[OSError("reset"), good]),
            patch.object(backfill.time, "sleep"),
            patch("builtins.print"),
        ):
            result = backfill.fetch_history(1, 2, date(2026, 11, 3), date(2026, 12, 2))
        self.assertEqual(result, {"ok": True})

    def test_same_cities_and_fields_as_the_lambda(self):
        self.assertEqual(backfill.CITIES, handler.CITIES)
        self.assertEqual(backfill.HOURLY_FIELDS, handler.CURRENT_FIELDS)


if __name__ == "__main__":
    unittest.main()
