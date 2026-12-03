-- Health check: duplicate_rows should be 0, and missing_hours should be 0
-- for every complete day.
SELECT
    "date",
    COUNT(*)                                                  AS readings,
    COUNT(*) - COUNT(DISTINCT (city, observed_hour))          AS duplicate_rows,
    3 * 24 - COUNT(DISTINCT (city, observed_hour))            AS missing_hours,
    COUNT_IF(source = 'live')                                 AS live_rows,
    COUNT_IF(source = 'backfill')                             AS backfill_rows
FROM weatherflow.weather
WHERE "date" >= CAST(current_date - INTERVAL '30' DAY AS varchar)
GROUP BY "date"
ORDER BY "date" DESC;
