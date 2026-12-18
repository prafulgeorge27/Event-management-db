-- 08_indexing_performance.sql: indexes and query tuning
--
-- InnoDB already indexes every PRIMARY KEY, UNIQUE and FOREIGN KEY column.
-- The extra indexes here are for the queries that run most often, on
-- WHERE / JOIN / ORDER BY columns that aren't covered yet. Each one is
-- checked with EXPLAIN before and after, on a participants table with
-- 100,000 extra rows.
USE event_management;

-- 1. indexes that are already there (PK, UNIQUE, FK)
SHOW INDEX FROM participants;
SHOW INDEX FROM events;

-- 2. test data: 100,000 extra participants from a recursive CTE.
-- One INSERT ... SELECT is much faster than inserting row by row.
SET SESSION cte_max_recursion_depth = 100000;

INSERT INTO participants (first_name, last_name, email, city, date_of_birth)
WITH RECURSIVE seq (n) AS (
    SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 100000
)
SELECT CONCAT('First', n),
       CONCAT('Last', LPAD(n MOD 5000, 4, '0')),
       CONCAT('bulk', n, '@load.example'),
       ELT(1 + n MOD 8, 'Berlin','Potsdam','Hamburg','Hannover','Munich','Cologne','Leipzig','Dresden'),
       DATE('1960-01-01') + INTERVAL (n MOD 15000) DAY
FROM seq;

SELECT COUNT(*) AS participants_now FROM participants;
ANALYZE TABLE participants;

-- 3. box office looks up a customer by last name
-- before the index: type = ALL (full scan of ~100k rows)
EXPLAIN
SELECT participant_id, first_name, last_name, email
FROM participants
WHERE last_name = 'Last0042';

EXPLAIN ANALYZE
SELECT participant_id, first_name, last_name, email
FROM participants
WHERE last_name = 'Last0042';

-- composite index: last_name first because it's always searched and narrows
-- things down the most, first_name second for when the search includes it
-- (it also helps ORDER BY)
CREATE INDEX idx_participants_name ON participants (last_name, first_name);

-- after: type = ref, key = idx_participants_name, about 20 rows examined
EXPLAIN
SELECT participant_id, first_name, last_name, email
FROM participants
WHERE last_name = 'Last0042';

EXPLAIN ANALYZE
SELECT participant_id, first_name, last_name, email
FROM participants
WHERE last_name = 'Last0042';

-- leftmost-prefix rule: searching by first_name only can't use the
-- composite index (type = ALL again)
EXPLAIN
SELECT participant_id FROM participants WHERE first_name = 'First42';

-- 4. event catalogue: upcoming published events by date.
-- With an index on (status, start_datetime) MySQL can jump straight to the
-- 'Published' rows and read them in date order, so there's no filesort.
EXPLAIN
SELECT event_id, title, start_datetime
FROM events
WHERE status = 'Published' AND start_datetime > NOW()
ORDER BY start_datetime;

CREATE INDEX idx_events_status_start ON events (status, start_datetime);

EXPLAIN
SELECT event_id, title, start_datetime
FROM events
WHERE status = 'Published' AND start_datetime > NOW()
ORDER BY start_datetime;

-- 5. the monthly sales report filters bookings by status and date
CREATE INDEX idx_bookings_status_date ON bookings (status, booking_date);

EXPLAIN
SELECT DATE_FORMAT(booking_date, '%Y-%m') AS month, SUM(total_amount)
FROM bookings
WHERE status = 'Confirmed' AND booking_date >= '2026-01-01'
GROUP BY month;

-- 6. an index I left out on purpose
-- payments.payment_method only has 5 distinct values. An index on it would
-- take up space and slow down writes, and the optimizer would still pick a
-- table scan. Every index makes INSERT and UPDATE a bit slower, so only the
-- 3 indexes above were added.

-- 7. clean up: delete the test rows (the indexes stay)
DELETE FROM participants WHERE email LIKE 'bulk%@load.example';
SELECT COUNT(*) AS participants_after_cleanup FROM participants;
SHOW INDEX FROM participants;
