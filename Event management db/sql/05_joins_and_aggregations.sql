-- 05_joins_and_aggregations.sql: reporting queries
-- Each query answers a question an event manager might ask.
USE event_management;


-- ---------- JOINS ----------

-- J1. INNER JOIN over 4 tables: event list with the organizer, venue and
-- category names instead of the foreign key numbers
SELECT e.event_id,
       e.title,
       c.category_name,
       o.organizer_name,
       CONCAT(v.venue_name, ', ', v.city) AS venue,
       DATE_FORMAT(e.start_datetime, '%d %b %Y %H:%i') AS starts,
       e.status
FROM events e
JOIN categories c ON c.category_id = e.category_id
JOIN organizers o ON o.organizer_id = e.organizer_id
JOIN venues v ON v.venue_id = e.venue_id
ORDER BY e.start_datetime;

-- J2. join through the junction table (many-to-many):
-- agenda of the Berlin AI Summit 2027 with its speakers
SELECT s.session_title,
       DATE_FORMAT(s.start_time, '%a %H:%i') AS starts,
       s.room,
       CONCAT(sp.first_name, ' ', sp.last_name) AS speaker,
       ss.speaker_role
FROM sessions s
JOIN session_speakers ss ON ss.session_id = s.session_id
JOIN speakers sp ON sp.speaker_id = ss.speaker_id
JOIN events e ON e.event_id = s.event_id
WHERE e.title = 'Berlin AI Summit 2027'
ORDER BY s.start_time, ss.speaker_role;

-- J3. LEFT JOIN: every participant and how many bookings they made,
-- including people who never booked (count = 0)
SELECT p.participant_id,
       CONCAT(p.first_name, ' ', p.last_name) AS participant,
       COUNT(b.booking_id) AS bookings
FROM participants p
LEFT JOIN bookings b ON b.participant_id = p.participant_id
GROUP BY p.participant_id, participant
ORDER BY bookings DESC, participant
LIMIT 10;

-- J4. LEFT JOIN + IS NULL (anti-join): registered users who never booked,
-- e.g. to send them a newsletter
SELECT p.participant_id, p.first_name, p.last_name, p.email
FROM participants p
LEFT JOIN bookings b ON b.participant_id = p.participant_id
WHERE b.booking_id IS NULL;

-- J5. RIGHT JOIN: all speakers, also the ones not on any agenda yet
SELECT CONCAT(sp.first_name, ' ', sp.last_name) AS speaker,
       COUNT(ss.session_id) AS sessions_given
FROM session_speakers ss
RIGHT JOIN speakers sp ON sp.speaker_id = ss.speaker_id
GROUP BY sp.speaker_id, speaker
ORDER BY sessions_given DESC, speaker;

-- J6. FULL OUTER JOIN. MySQL doesn't have one, so it's LEFT JOIN UNION
-- RIGHT JOIN. Shows every venue and every event, including venues that were
-- never used. Events without a venue would show up too, but the NOT NULL
-- foreign key means there aren't any.
SELECT v.venue_name, e.title
FROM venues v LEFT JOIN events e ON e.venue_id = v.venue_id
UNION
SELECT v.venue_name, e.title
FROM venues v RIGHT JOIN events e ON e.venue_id = v.venue_id
ORDER BY venue_name, title;

-- J7. SELF JOIN on the category hierarchy: sub-category -> parent
SELECT child.category_name AS category,
       COALESCE(parent.category_name, '-') AS parent_category
FROM categories child
LEFT JOIN categories parent ON parent.category_id = child.parent_category_id
ORDER BY parent_category, category;

-- J8. six tables: what a participant would see on a "My Tickets" page
SELECT b.booking_id,
       e.title,
       tt.type_name,
       t.ticket_code,
       t.price_paid,
       b.status AS booking_status,
       IF(ci.check_in_id IS NULL, 'not used', DATE_FORMAT(ci.checked_in_at, '%d.%m.%Y %H:%i')) AS checked_in
FROM participants p
JOIN bookings b ON b.participant_id = p.participant_id
JOIN tickets t ON t.booking_id = b.booking_id
JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
JOIN events e ON e.event_id = tt.event_id
LEFT JOIN check_ins ci ON ci.ticket_id = t.ticket_id
WHERE p.participant_id = 3
ORDER BY e.start_datetime;


-- ---------- AGGREGATIONS ----------

-- A1. tickets sold and revenue per event (valid bookings only).
-- The valid tickets are picked out in a derived table first and then LEFT
-- JOINed, so events with no valid sales still show up with 0. Filtering on
-- b.status in the outer WHERE would drop those events.
SELECT e.event_id,
       e.title,
       e.status,
       COUNT(s.ticket_id) AS tickets_sold,
       COALESCE(SUM(s.price_paid), 0) AS revenue_eur,
       ROUND(AVG(s.price_paid), 2) AS avg_ticket_price
FROM events e
LEFT JOIN (
    SELECT tt.event_id, t.ticket_id, t.price_paid
    FROM tickets t
    JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
    JOIN bookings b ON b.booking_id = t.booking_id
    WHERE b.status IN ('Confirmed','Pending')
) s ON s.event_id = e.event_id
GROUP BY e.event_id, e.title, e.status
ORDER BY revenue_eur DESC;

-- A2. GROUP BY + HAVING: categories that made more than 2,000 EUR
SELECT c.category_name,
       COUNT(DISTINCT e.event_id) AS events,
       SUM(t.price_paid) AS revenue_eur
FROM categories c
JOIN events e ON e.category_id = c.category_id
JOIN ticket_types tt ON tt.event_id = e.event_id
JOIN tickets t ON t.ticket_type_id = tt.ticket_type_id
JOIN bookings b ON b.booking_id = t.booking_id
WHERE b.status = 'Confirmed'
GROUP BY c.category_name
HAVING SUM(t.price_paid) > 2000
ORDER BY revenue_eur DESC;

-- A3. attendance (no-show) rate for completed events:
-- checked-in tickets / confirmed tickets
SELECT e.title,
       COUNT(t.ticket_id) AS confirmed_tickets,
       COUNT(ci.ticket_id) AS checked_in,
       ROUND(100 * COUNT(ci.ticket_id) / COUNT(t.ticket_id), 1) AS attendance_pct
FROM events e
JOIN ticket_types tt ON tt.event_id = e.event_id
JOIN tickets t ON t.ticket_type_id = tt.ticket_type_id
JOIN bookings b ON b.booking_id = t.booking_id AND b.status = 'Confirmed'
LEFT JOIN check_ins ci ON ci.ticket_id = t.ticket_id
WHERE e.status = 'Completed'
GROUP BY e.event_id, e.title
ORDER BY attendance_pct DESC;

-- A4. monthly sales: confirmed revenue by booking month
SELECT DATE_FORMAT(b.booking_date, '%Y-%m') AS month,
       COUNT(DISTINCT b.booking_id) AS bookings,
       SUM(b.total_amount) AS revenue_eur
FROM bookings b
WHERE b.status = 'Confirmed'
GROUP BY month
ORDER BY month;

-- A5. which payment methods people use and how often they fail
SELECT payment_method,
       COUNT(*) AS attempts,
       SUM(payment_status = 'Failed') AS failed,
       ROUND(100 * SUM(payment_status = 'Failed') / COUNT(*), 1) AS failure_pct,
       SUM(CASE WHEN payment_status = 'Completed' THEN amount ELSE 0 END) AS collected_eur
FROM payments
GROUP BY payment_method
ORDER BY collected_eur DESC;

-- A6. how full each upcoming event is compared to the venue capacity
SELECT e.title,
       v.venue_name,
       v.capacity,
       COUNT(t.ticket_id) AS sold,
       ROUND(100 * COUNT(t.ticket_id) / v.capacity, 2) AS utilisation_pct
FROM events e
JOIN venues v ON v.venue_id = e.venue_id
LEFT JOIN ticket_types tt ON tt.event_id = e.event_id
LEFT JOIN tickets t ON t.ticket_type_id = tt.ticket_type_id
    AND t.booking_id IN (SELECT booking_id FROM bookings WHERE status IN ('Confirmed','Pending'))
WHERE e.status = 'Published'
GROUP BY e.event_id, e.title, v.venue_name, v.capacity
ORDER BY utilisation_pct DESC;

-- A7. top 5 customers by total spend (MIN, MAX and SUM together)
SELECT CONCAT(p.first_name, ' ', p.last_name) AS participant,
       COUNT(*) AS bookings,
       SUM(b.total_amount) AS lifetime_spend_eur,
       MIN(b.booking_date) AS first_booking,
       MAX(b.booking_date) AS last_booking
FROM participants p
JOIN bookings b ON b.participant_id = p.participant_id
WHERE b.status = 'Confirmed'
GROUP BY p.participant_id, participant
ORDER BY lifetime_spend_eur DESC
LIMIT 5;
