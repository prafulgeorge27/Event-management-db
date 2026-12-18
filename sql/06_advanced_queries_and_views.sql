-- 06_advanced_queries_and_views.sql
-- Subqueries, CTEs (one recursive), window functions, CASE and views.
-- Needs MySQL 8.0+ for the CTEs and window functions.
USE event_management;


-- ---------- SUBQUERIES ----------

-- S1. scalar subquery: ticket types priced above the average
SELECT e.title, tt.type_name, tt.price,
       (SELECT ROUND(AVG(price), 2) FROM ticket_types) AS overall_avg
FROM ticket_types tt
JOIN events e ON e.event_id = tt.event_id
WHERE tt.price > (SELECT AVG(price) FROM ticket_types)
ORDER BY tt.price DESC;

-- S2. IN subquery: participants who were checked in at least once at a
-- 'Music' event (or one of its sub-categories)
SELECT DISTINCT p.first_name, p.last_name
FROM participants p
WHERE p.participant_id IN (
    SELECT b.participant_id
    FROM bookings b
    JOIN tickets t ON t.booking_id = b.booking_id
    JOIN check_ins ci ON ci.ticket_id = t.ticket_id
    JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
    JOIN events e ON e.event_id = tt.event_id
    JOIN categories c ON c.category_id = e.category_id
    WHERE c.category_name = 'Music'
       OR c.parent_category_id = (SELECT category_id FROM categories WHERE category_name = 'Music')
)
ORDER BY p.last_name;

-- S3. correlated subquery: each participant's most expensive booking
SELECT p.first_name, p.last_name, b.booking_id, b.total_amount
FROM bookings b
JOIN participants p ON p.participant_id = b.participant_id
WHERE b.status = 'Confirmed'
  AND b.total_amount = (SELECT MAX(b2.total_amount)
                        FROM bookings b2
                        WHERE b2.participant_id = b.participant_id
                          AND b2.status = 'Confirmed')
ORDER BY b.total_amount DESC
LIMIT 10;

-- S4. NOT EXISTS: confirmed bookings for completed events where nobody on
-- the booking turned up (no ticket was scanned), for a no-show follow-up
SELECT b.booking_id, p.email, b.total_amount
FROM bookings b
JOIN participants p ON p.participant_id = b.participant_id
WHERE b.status = 'Confirmed'
  AND EXISTS (SELECT 1 FROM tickets t
              JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
              JOIN events e ON e.event_id = tt.event_id
              WHERE t.booking_id = b.booking_id AND e.status = 'Completed')
  AND NOT EXISTS (SELECT 1 FROM tickets t
                  JOIN check_ins ci ON ci.ticket_id = t.ticket_id
                  WHERE t.booking_id = b.booking_id);

-- S5. data check: confirmed bookings where the completed payments don't
-- add up to the booking total. Should return nothing.
SELECT b.booking_id, b.total_amount,
       COALESCE((SELECT SUM(amount) FROM payments pm
                 WHERE pm.booking_id = b.booking_id
                   AND pm.payment_status = 'Completed'), 0) AS paid
FROM bookings b
WHERE b.status = 'Confirmed'
HAVING paid <> b.total_amount;


-- ---------- CTEs ----------

-- C1. recursive CTE: walk down the category hierarchy and print it as a
-- tree with the depth and full path
WITH RECURSIVE category_tree AS (
    SELECT category_id, category_name, parent_category_id,
           0 AS depth,
           CAST(category_name AS CHAR(200)) AS path
    FROM categories
    WHERE parent_category_id IS NULL
    UNION ALL
    SELECT c.category_id, c.category_name, c.parent_category_id,
           ct.depth + 1,
           CONCAT(ct.path, ' > ', c.category_name)
    FROM categories c
    JOIN category_tree ct ON c.parent_category_id = ct.category_id
)
SELECT CONCAT(REPEAT('    ', depth), category_name) AS category_tree, depth, path
FROM category_tree
ORDER BY path;

-- C2. CTE in two steps: revenue per organizer and their share of the total
WITH valid_sales AS (
    SELECT e.organizer_id, t.price_paid
    FROM tickets t
    JOIN bookings b ON b.booking_id = t.booking_id AND b.status = 'Confirmed'
    JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
    JOIN events e ON e.event_id = tt.event_id
),
organizer_revenue AS (
    SELECT organizer_id, SUM(price_paid) AS revenue
    FROM valid_sales
    GROUP BY organizer_id
)
SELECT o.organizer_name,
       r.revenue AS revenue_eur,
       ROUND(100 * r.revenue / (SELECT SUM(revenue) FROM organizer_revenue), 1) AS share_pct
FROM organizer_revenue r
JOIN organizers o ON o.organizer_id = r.organizer_id
ORDER BY revenue_eur DESC;


-- ---------- WINDOW FUNCTIONS ----------

-- W1. RANK events by revenue within their parent category
WITH event_revenue AS (
    SELECT e.event_id, e.title,
           COALESCE(pc.category_name, c.category_name) AS main_category,
           SUM(t.price_paid) AS revenue
    FROM events e
    JOIN categories c ON c.category_id = e.category_id
    LEFT JOIN categories pc ON pc.category_id = c.parent_category_id
    JOIN ticket_types tt ON tt.event_id = e.event_id
    JOIN tickets t ON t.ticket_type_id = tt.ticket_type_id
    JOIN bookings b ON b.booking_id = t.booking_id AND b.status = 'Confirmed'
    GROUP BY e.event_id, e.title, main_category
)
SELECT main_category, title, revenue,
       RANK() OVER (PARTITION BY main_category ORDER BY revenue DESC) AS rank_in_category
FROM event_revenue
ORDER BY main_category, rank_in_category;

-- W2. running total of ticket sales for the Berlin AI Summit 2027, to see
-- how fast it's selling
SELECT DATE(b.booking_date) AS sale_day,
       COUNT(t.ticket_id) AS tickets_that_day,
       SUM(COUNT(t.ticket_id)) OVER (ORDER BY DATE(b.booking_date)) AS running_total
FROM tickets t
JOIN bookings b ON b.booking_id = t.booking_id
JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
JOIN events e ON e.event_id = tt.event_id
WHERE e.title = 'Berlin AI Summit 2027'
  AND b.status IN ('Confirmed','Pending')
GROUP BY sale_day
ORDER BY sale_day;

-- W3. LAG: change in confirmed revenue from one month to the next
WITH monthly AS (
    SELECT DATE_FORMAT(booking_date, '%Y-%m') AS month,
           SUM(total_amount) AS revenue
    FROM bookings
    WHERE status = 'Confirmed'
    GROUP BY month
)
SELECT month, revenue,
       LAG(revenue) OVER (ORDER BY month) AS previous_month,
       revenue - LAG(revenue) OVER (ORDER BY month) AS change_eur
FROM monthly
ORDER BY month;

-- W4. ROW_NUMBER: first three buyers of every upcoming event
-- (e.g. to send them an "early supporter" thank-you)
WITH buyers AS (
    SELECT e.title,
           CONCAT(p.first_name, ' ', p.last_name) AS participant,
           b.booking_date,
           ROW_NUMBER() OVER (PARTITION BY e.event_id ORDER BY b.booking_date) AS buyer_no
    FROM bookings b
    JOIN participants p ON p.participant_id = b.participant_id
    JOIN tickets t ON t.booking_id = b.booking_id
    JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
    JOIN events e ON e.event_id = tt.event_id
    WHERE e.status = 'Published' AND b.status = 'Confirmed'
    GROUP BY e.event_id, e.title, b.booking_id, participant, b.booking_date
)
SELECT title, buyer_no, participant, booking_date
FROM buyers
WHERE buyer_no <= 3
ORDER BY title, buyer_no;

-- W5. CASE: put participants into groups by how much they've spent
SELECT CONCAT(p.first_name, ' ', p.last_name) AS participant,
       COALESCE(SUM(b.total_amount), 0) AS spend_eur,
       CASE
           WHEN COALESCE(SUM(b.total_amount), 0) >= 1000 THEN 'Gold'
           WHEN COALESCE(SUM(b.total_amount), 0) >= 300 THEN 'Silver'
           WHEN COALESCE(SUM(b.total_amount), 0) > 0 THEN 'Bronze'
           ELSE 'Prospect'
       END AS segment
FROM participants p
LEFT JOIN bookings b ON b.participant_id = p.participant_id AND b.status = 'Confirmed'
GROUP BY p.participant_id, participant
ORDER BY spend_eur DESC;


-- ---------- VIEWS ----------
-- Saved queries for staff dashboards and reports. They hide the joins, and
-- a read-only user could be given the views instead of the tables.

-- V1. sales summary per event
CREATE OR REPLACE VIEW vw_event_sales_summary AS
SELECT e.event_id,
       e.title,
       e.status,
       e.start_datetime,
       v.venue_name,
       v.capacity,
       COUNT(s.ticket_id) AS tickets_sold,
       COALESCE(SUM(s.price_paid), 0) AS revenue_eur,
       ROUND(100 * COUNT(s.ticket_id) / v.capacity, 2) AS capacity_used_pct
FROM events e
JOIN venues v ON v.venue_id = e.venue_id
LEFT JOIN (
    SELECT tt.event_id, t.ticket_id, t.price_paid
    FROM tickets t
    JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
    JOIN bookings b ON b.booking_id = t.booking_id
    WHERE b.status IN ('Confirmed','Pending')
) s ON s.event_id = e.event_id
GROUP BY e.event_id, e.title, e.status, e.start_datetime, v.venue_name, v.capacity;

-- V2. how many tickets of each type are left, for events on sale
CREATE OR REPLACE VIEW vw_ticket_availability AS
SELECT e.event_id,
       e.title,
       tt.ticket_type_id,
       tt.type_name,
       tt.price,
       tt.quota,
       COUNT(b.booking_id) AS sold,
       tt.quota - COUNT(b.booking_id) AS remaining,
       CASE WHEN tt.quota - COUNT(b.booking_id) = 0 THEN 'SOLD OUT'
            WHEN tt.quota - COUNT(b.booking_id) <= 0.1 * tt.quota THEN 'ALMOST GONE'
            ELSE 'AVAILABLE' END AS availability
FROM ticket_types tt
JOIN events e ON e.event_id = tt.event_id
LEFT JOIN tickets t ON t.ticket_type_id = tt.ticket_type_id
LEFT JOIN bookings b ON b.booking_id = t.booking_id AND b.status IN ('Confirmed','Pending')
WHERE e.status = 'Published'
GROUP BY e.event_id, e.title, tt.ticket_type_id, tt.type_name, tt.price, tt.quota;

-- V3. participant summary for analysts, without the personal data they
-- don't need (no email, phone or date of birth) - data minimisation
CREATE OR REPLACE VIEW vw_participant_activity AS
SELECT p.participant_id,
       p.city,
       TIMESTAMPDIFF(YEAR, p.date_of_birth, CURDATE()) AS age,
       COUNT(DISTINCT b.booking_id) AS confirmed_bookings,
       COALESCE(SUM(b.total_amount), 0) AS total_spend_eur
FROM participants p
LEFT JOIN bookings b ON b.participant_id = p.participant_id AND b.status = 'Confirmed'
GROUP BY p.participant_id, p.city, age;

-- trying out the views
SELECT * FROM vw_event_sales_summary ORDER BY start_datetime;
SELECT * FROM vw_ticket_availability ORDER BY title, price;

SELECT city, COUNT(*) AS participants, ROUND(AVG(age)) AS avg_age,
       SUM(total_spend_eur) AS spend_eur
FROM vw_participant_activity
GROUP BY city
ORDER BY spend_eur DESC;
