-- 04_crud_operations.sql: Create, Read, Update, Delete
-- Each block is something staff at an event company would actually do.
-- Run after 01-03 on a fresh database.
USE event_management;
SET SQL_SAFE_UPDATES = 0;  -- Workbench blocks UPDATE/DELETE without a key in WHERE otherwise


-- ---------- CREATE ----------

-- C1. a new participant signs up on the website
INSERT INTO participants (first_name, last_name, email, phone, date_of_birth, city)
VALUES ('Praveen', 'Nair', 'praveen.nair@mail.example', '+49 151 2223334', '1999-08-14', 'Berlin');

-- C2. an organizer creates a new event. It starts as 'Draft' (the default)
-- so nobody can see it or buy tickets until the agenda and prices are done.
INSERT INTO events (organizer_id, venue_id, category_id, title, description, start_datetime, end_datetime)
VALUES (4, 2, 9, 'Potsdam Founders Breakfast',
        'Morning pitches and networking for early-stage founders.',
        '2027-03-25 08:00:00', '2027-03-25 12:00:00');

SET @new_event = LAST_INSERT_ID();

-- C3. its ticket types, two rows in one insert
INSERT INTO ticket_types (event_id, type_name, price, quota, sales_start, sales_end)
VALUES (@new_event, 'Founder', 15.00, 120, '2026-12-01 00:00:00', '2027-03-25 08:00:00'),
       (@new_event, 'Investor', 0.00, 30, '2026-12-01 00:00:00', '2027-03-25 08:00:00');

-- C4. add a new speaker and put them on the agenda (many-to-many)
INSERT INTO speakers (first_name, last_name, email, organisation, bio)
VALUES ('Hanna', 'Berg', 'hanna.berg@speakers.example', 'Angel Circle', 'Business angel and mentor.');

SET @new_speaker = LAST_INSERT_ID();

INSERT INTO sessions (event_id, session_title, room, start_time, end_time)
VALUES (@new_event, 'How Angels Pick Start-ups', 'Pavilion', '2027-03-25 09:00:00', '2027-03-25 10:00:00');

INSERT INTO session_speakers (session_id, speaker_id, speaker_role)
VALUES (LAST_INSERT_ID(), @new_speaker, 'Keynote');

-- C5. publish the event once it's ready
UPDATE events SET status = 'Published' WHERE event_id = @new_event;


-- ---------- READ ----------

-- R1. event catalogue: everything that can be booked right now
SELECT event_id, title, start_datetime, status
FROM events
WHERE status = 'Published'
ORDER BY start_datetime;

-- R2. LIKE: events with "AI" or "Jazz" in the title
SELECT event_id, title
FROM events
WHERE title LIKE '%AI%' OR title LIKE '%Jazz%';

-- R3. BETWEEN: events in the first half of 2027
SELECT title, start_datetime
FROM events
WHERE start_datetime BETWEEN '2027-01-01' AND '2027-06-30 23:59:59'
ORDER BY start_datetime;

-- R4. IN + a calculated column: participants from Berlin or Potsdam with
-- their age worked out from date_of_birth (derived attribute)
SELECT first_name, last_name, city,
       TIMESTAMPDIFF(YEAR, date_of_birth, CURDATE()) AS age
FROM participants
WHERE city IN ('Berlin', 'Potsdam')
ORDER BY last_name
LIMIT 10;

-- R5. the 5 most expensive ticket types
SELECT ticket_type_id, event_id, type_name, price
FROM ticket_types
ORDER BY price DESC
LIMIT 5;

-- R6. venues that hold more than 500 people
SELECT venue_name, city, capacity
FROM venues
WHERE capacity > 500
ORDER BY capacity DESC;


-- ---------- UPDATE ----------

-- U1. a participant changes their phone number
UPDATE participants
SET phone = '+49 151 9998887'
WHERE email = 'praveen.nair@mail.example';

-- U2. 10% price rise for 'Standard' tickets of future events.
-- Tickets that were already sold keep their old price_paid.
UPDATE ticket_types tt
JOIN events e ON e.event_id = tt.event_id
SET tt.price = ROUND(tt.price * 1.10, 2)
WHERE tt.type_name = 'Standard'
  AND e.status = 'Published'
  AND e.start_datetime > NOW();

SELECT tt.event_id, tt.type_name, tt.price
FROM ticket_types tt
JOIN events e ON e.event_id = tt.event_id
WHERE tt.type_name = 'Standard' AND e.status = 'Published';

-- U3. move the new event (and its sessions) one hour later.
-- The session trigger checks the session is still inside the event.
UPDATE events
SET start_datetime = start_datetime + INTERVAL 1 HOUR,
    end_datetime = end_datetime + INTERVAL 1 HOUR
WHERE event_id = @new_event;

UPDATE sessions
SET start_time = start_time + INTERVAL 1 HOUR,
    end_time = end_time + INTERVAL 1 HOUR
WHERE event_id = @new_event;

SELECT e.title, e.start_datetime, s.session_title, s.start_time
FROM events e
JOIN sessions s ON s.event_id = e.event_id
WHERE e.event_id = @new_event;


-- ---------- DELETE ----------

-- D1. take the speaker off the agenda. Only the link row goes, the speaker
-- and the session are still there.
DELETE FROM session_speakers WHERE speaker_id = @new_speaker;

-- D2. delete the new event again (set back to Draft first). ON DELETE CASCADE
-- removes its ticket types and sessions as well. This only works because no
-- tickets were sold for it.
UPDATE events SET status = 'Draft' WHERE event_id = @new_event;
DELETE FROM events WHERE event_id = @new_event;

SELECT COUNT(*) AS leftover_ticket_types FROM ticket_types WHERE event_id = @new_event;
SELECT COUNT(*) AS leftover_sessions FROM sessions WHERE event_id = @new_event;

-- D3. a participant who never booked anything asks to be deleted (GDPR).
-- Someone with bookings can't be deleted because of ON DELETE RESTRICT,
-- 09_tests.sql shows that.
DELETE FROM participants
WHERE email = 'praveen.nair@mail.example'
  AND participant_id NOT IN (SELECT participant_id FROM bookings);

SELECT COUNT(*) AS praveen_rows FROM participants WHERE email = 'praveen.nair@mail.example';
