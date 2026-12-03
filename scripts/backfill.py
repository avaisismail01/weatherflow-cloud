"""Backfill: download the last 30 complete days of hourly weather, one JSON file per city.

This runs on your laptop, not in AWS. It only writes local files (data/ is
ignored by git). Upload them afterwards with the AWS CLI:

    python scripts/backfill.py
    aws s3 cp data/weather_backfill s3://YOUR-BUCKET/raw/weather_backfill --recursive
"""

import json
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import urlopen

API_URL = "https://api.open-meteo.com/v1/forecast"
HOURLY_FIELDS = "temperature_2m,relative_humidity_2m,precipitation,wind_speed_10m"
DAYS = 30
ATTEMPTS = 3
OUT_DIR = Path(__file__).parents[1] / "data" / "weather_backfill"

# Must match the Lambda's cities. A unit test checks this.
CITIES = {
    "Berlin": (52.52437, 13.41053),
    "Munich": (48.13743, 11.57549),
    "Nuremberg": (49.45421, 11.07752),
}


def date_range(today, days=DAYS):
    """The last `days` complete days. Today is left out because it isn't over yet."""
    return today - timedelta(days=days), today - timedelta(days=1)


def fetch_history(latitude, longitude, start, end):
    query = urlencode(
        {
            "latitude": latitude,
            "longitude": longitude,
            "hourly": HOURLY_FIELDS,
            "start_date": start.isoformat(),
            "end_date": end.isoformat(),
        }
    )
    for attempt in range(1, ATTEMPTS + 1):
        try:
            with urlopen(f"{API_URL}?{query}", timeout=30) as response:
                return json.load(response)
        except HTTPError:
            raise  # the API answered with an error; asking again won't help
        except OSError as error:  # dropped connection or timeout
            if attempt == ATTEMPTS:
                raise
            print(f"Connection problem ({error}), trying again...")
            time.sleep(2 * attempt)


def main():
    start, end = date_range(datetime.now(timezone.utc).date())
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    for city, (latitude, longitude) in CITIES.items():
        # Same wrapper as the Lambda: the API response itself stays unchanged.
        record = {
            "city": city,
            "fetched_at": datetime.now(timezone.utc).isoformat(),
            "response": fetch_history(latitude, longitude, start, end),
        }
        path = OUT_DIR / f"{city.lower()}_{start}_{end}.json"
        path.write_text(json.dumps(record), encoding="utf-8")
        hours = len(record["response"]["hourly"]["time"])
        print(f"{city}: {hours} hourly readings -> {path.name}")


if __name__ == "__main__":
    main()
