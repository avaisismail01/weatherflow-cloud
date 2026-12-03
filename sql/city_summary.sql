-- Compare the cities over the last 30 days.
SELECT
    city,
    COUNT(*)                       AS readings,
    ROUND(AVG(temperature_c), 1)   AS avg_temp_c,
    MIN(temperature_c)             AS min_temp_c,
    MAX(temperature_c)             AS max_temp_c,
    ROUND(AVG(humidity_pct), 0)    AS avg_humidity_pct,
    MAX(wind_speed_kmh)            AS max_wind_kmh
FROM weatherflow.weather
WHERE "date" >= CAST(current_date - INTERVAL '30' DAY AS varchar)
GROUP BY city
ORDER BY avg_temp_c DESC;
