-- Average temperature per city and day, and the change from the day before.
WITH daily AS (
    SELECT
        city,
        "date",
        AVG(temperature_c) AS avg_temp_c
    FROM weatherflow.weather
    WHERE "date" >= CAST(current_date - INTERVAL '30' DAY AS varchar)
    GROUP BY city, "date"
)
SELECT
    city,
    "date",
    ROUND(avg_temp_c, 1) AS avg_temp_c,
    ROUND(avg_temp_c - LAG(avg_temp_c) OVER (PARTITION BY city ORDER BY "date"), 1)
        AS change_from_previous_day
FROM daily
ORDER BY city, "date";
