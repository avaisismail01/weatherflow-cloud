"""Extract step: fetch current weather from Open-Meteo and save it as raw JSON in S3.

EventBridge runs this every hour. It writes one file per city, for example:
    raw/weather/date=2026-12-03/hour=14/berlin.json
"""

import json
import logging
import os
from datetime import datetime, timezone
from urllib.parse import urlencode
from urllib.request import urlopen

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

API_URL = "https://api.open-meteo.com/v1/forecast"
CURRENT_FIELDS = "temperature_2m,relative_humidity_2m,precipitation,wind_speed_10m"

# Same cities as weatherflow-etl. The coordinates are fixed, so we don't
# need to call the geocoding API every hour.
CITIES = {
    "Berlin": (52.52437, 13.41053),
    "Munich": (48.13743, 11.57549),
    "Nuremberg": (49.45421, 11.07752),
}

# Created once and reused while AWS keeps this Lambda warm.
s3 = boto3.client("s3")


def fetch_weather(latitude, longitude):
    """Call the API. urlopen raises an error for any 4xx/5xx answer."""
    query = urlencode(
        {"latitude": latitude, "longitude": longitude, "current": CURRENT_FIELDS}
    )
    with urlopen(f"{API_URL}?{query}", timeout=10) as response:
        return json.load(response)


def build_key(city, run_time):
    """The same city and hour always give the same key, so a retry
    overwrites the file instead of creating a duplicate."""
    return f"raw/weather/date={run_time:%Y-%m-%d}/hour={run_time:%H}/{city.lower()}.json"


def get_run_time(event):
    """Use the time EventBridge scheduled the run; a manual test has none, so use now."""
    if event.get("time"):
        return datetime.fromisoformat(event["time"]).astimezone(timezone.utc)
    return datetime.now(timezone.utc)


def lambda_handler(event, context):
    bucket = os.environ["DATA_LAKE_BUCKET"]
    run_time = get_run_time(event)
    saved, failed = [], []

    for city, (latitude, longitude) in CITIES.items():
        # One broken city must not stop the others.
        try:
            record = {
                "city": city,
                "fetched_at": datetime.now(timezone.utc).isoformat(),
                "response": fetch_weather(latitude, longitude),
            }
            key = build_key(city, run_time)
            s3.put_object(
                Bucket=bucket,
                Key=key,
                Body=json.dumps(record).encode("utf-8"),
                ContentType="application/json",
            )
            saved.append(key)
            logger.info("Saved %s", key)
        except Exception:
            logger.exception("Failed for %s", city)
            failed.append(city)

    # Fail the run loudly, so AWS retries it and a CloudWatch alarm can see it.
    if failed:
        raise RuntimeError(f"Extraction failed for: {', '.join(failed)}")

    return {"saved": saved}
