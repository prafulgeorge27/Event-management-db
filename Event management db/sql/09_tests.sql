-- 09_tests.sql: automated integrity tests
--
-- Each negative test runs a statement that a constraint or trigger should
-- reject. The helper procedure runs it inside a transaction, catches the
-- error, rolls back and writes down PASS or FAIL. The summary at the end
-- lists every rule that was checked.
USE event_management;

DROP TEMPORARY TABLE IF EXISTS test_results;
CREATE TEMPORARY TABLE test_results (
    test_no INT AUTO_INCREMENT PRIMARY KEY,
    rule VARCHAR(80),
    outcome VARCHAR(4),
    db_message VARCHAR(255)
);

DROP PROCEDURE IF EXISTS sp_expect_error;
DELIMITER //
CREATE PROCEDURE sp_expect_error(IN p_rule VARCHAR(80), IN p_sql TEXT)
BEGIN
    DECLARE v_msg VARCHAR(255);
    -- SQLWARNING is needed too, bad ENUM values come back as SQLSTATE 01000
    DECLARE EXIT HANDLER FOR SQLEXCEPTION, SQLWARNING
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        ROLLBACK;
        INSERT INTO test_results (rule, outcome, db_message) VALUES (p_rule, 'PASS', v_msg);
    END;

    SET @stmt = p_sql;
    START TRANSACTION;
    PREPARE s FROM @stmt;
    EXECUTE s;
    DEALLOCATE PREPARE s;
    ROLLBACK;  -- it got through, so undo it
    INSERT INTO test_results (rule, outcome, db_message)
    VALUES (p_rule, 'FAIL', 'statement was NOT rejected');
END //
DELIMITER ;

-- values the tests need
SET @draft_tt = (SELECT tt.ticket_type_id FROM ticket_types tt JOIN events e USING (event_id)
                 WHERE e.status = 'Draft' LIMIT 1);
SET @vip_tt = (SELECT tt.ticket_type_id FROM ticket_types tt JOIN events e USING (event_id)
               WHERE e.title = 'Potsdam Spring Jazz' AND tt.type_name = 'VIP Table');
SET @open_tt = (SELECT tt.ticket_type_id FROM ticket_types tt JOIN events e USING (event_id)
                WHERE e.title = 'Berlin AI Summit 2027' AND tt.type_name = 'Standard');
SET @any_booking = (SELECT MIN(booking_id) FROM bookings WHERE status = 'Pending');
SET @cancelled_ticket = (SELECT MIN(t.ticket_id) FROM tickets t JOIN bookings b USING (booking_id)
                         WHERE b.status = 'Cancelled');
SET @used_ticket = (SELECT MIN(ticket_id) FROM check_ins);
SET @paid_booking = (SELECT MIN(booking_id) FROM bookings WHERE status = 'Confirmed' AND total_amount > 0);

-- entity integrity
CALL sp_expect_error('PRIMARY KEY - duplicate venue_id',
  'INSERT INTO venues (venue_id, venue_name, street, city, postal_code, capacity) VALUES (1, ''X'', ''Y'', ''Z'', ''1'', 10)');
CALL sp_expect_error('Composite PK - same speaker twice in one session',
  'INSERT INTO session_speakers (session_id, speaker_id) VALUES (1, 1)');

-- domain integrity
CALL sp_expect_error('NOT NULL - event without title',
  'INSERT INTO events (organizer_id, venue_id, category_id, title, start_datetime, end_datetime) VALUES (1, 1, 1, NULL, ''2027-01-01 10:00'', ''2027-01-01 12:00'')');
CALL sp_expect_error('UNIQUE - duplicate participant email',
  'INSERT INTO participants (first_name, last_name, email) SELECT ''A'', ''B'', email FROM participants LIMIT 1');
CALL sp_expect_error('UNIQUE - two ticket types with same name per event',
  'INSERT INTO ticket_types (event_id, type_name, price, quota, sales_start, sales_end) VALUES (8, ''VIP'', 10, 10, ''2026-01-01'', ''2027-01-01'')');
CALL sp_expect_error('CHECK - venue capacity must be > 0',
  'INSERT INTO venues (venue_name, street, city, postal_code, capacity) VALUES (''Tiny'', ''S'', ''C'', ''1'', 0)');
CALL sp_expect_error('CHECK - event must end after it starts',
  'UPDATE events SET end_datetime = start_datetime - INTERVAL 1 HOUR WHERE event_id = 8');
CALL sp_expect_error('CHECK - ticket price cannot be negative',
  'UPDATE ticket_types SET price = -5 WHERE ticket_type_id = 1');
CALL sp_expect_error('CHECK - email must look like an email',
  'INSERT INTO participants (first_name, last_name, email) VALUES (''No'', ''Mail'', ''not-an-email'')');
CALL sp_expect_error('ENUM - invalid booking status',
  'UPDATE bookings SET status = ''Shipped'' WHERE booking_id = 1');

-- referential integrity
CALL sp_expect_error('FOREIGN KEY - ticket for non-existing booking',
  CONCAT('INSERT INTO tickets (booking_id, ticket_type_id, ticket_code, price_paid) VALUES (999999, ', @open_tt, ', ''TTEST0000001'', 10)'));
CALL sp_expect_error('ON DELETE RESTRICT - participant with bookings',
  'DELETE FROM participants WHERE participant_id = (SELECT participant_id FROM bookings LIMIT 1)');
CALL sp_expect_error('ON DELETE RESTRICT - venue that hosts events',
  'DELETE FROM venues WHERE venue_id = 1');

-- business rules (triggers)
CALL sp_expect_error('TRIGGER R1 - no sales for Draft events',
  CONCAT('INSERT INTO tickets (booking_id, ticket_type_id, ticket_code, price_paid) VALUES (', @any_booking, ', ', @draft_tt, ', NULL, NULL)'));
CALL sp_expect_error('TRIGGER R2 - ticket type quota (sold out)',
  CONCAT('INSERT INTO tickets (booking_id, ticket_type_id, ticket_code, price_paid) VALUES (', @any_booking, ', ', @vip_tt, ', NULL, NULL)'));
CALL sp_expect_error('TRIGGER R6 - session outside event time',
  'INSERT INTO sessions (event_id, session_title, start_time, end_time) VALUES (8, ''Too late'', ''2027-06-01 10:00'', ''2027-06-01 11:00'')');
CALL sp_expect_error('TRIGGER R7 - check-in of a cancelled booking',
  CONCAT('INSERT INTO check_ins (ticket_id, gate) VALUES (', @cancelled_ticket, ', ''Gate A'')'));
CALL sp_expect_error('UNIQUE (1:1) - ticket scanned twice',
  CONCAT('INSERT INTO check_ins (ticket_id, gate) VALUES (', @used_ticket, ', ''Gate B'')'));
CALL sp_expect_error('TRIGGER R8 - payment larger than the booking total',
  CONCAT('INSERT INTO payments (booking_id, amount, payment_method, transaction_ref) VALUES (', @paid_booking, ', 1.00, ''Cash'', ''TXN-TEST-1'')'));

-- positive checks: the data should already be consistent
INSERT INTO test_results (rule, outcome, db_message)
SELECT 'R4 - booking totals = sum of tickets',
       IF(COUNT(*) = 0, 'PASS', 'FAIL'),
       CONCAT(COUNT(*), ' booking(s) out of sync')
FROM bookings b
WHERE b.total_amount <> (SELECT COALESCE(SUM(price_paid), 0) FROM tickets t WHERE t.booking_id = b.booking_id);

INSERT INTO test_results (rule, outcome, db_message)
SELECT 'R2 - no ticket type sold beyond quota',
       IF(COUNT(*) = 0, 'PASS', 'FAIL'),
       CONCAT(COUNT(*), ' ticket type(s) oversold')
FROM vw_ticket_availability
WHERE remaining < 0;

INSERT INTO test_results (rule, outcome, db_message)
SELECT 'R5 - every booking has an audit-log entry',
       IF(COUNT(*) = 0, 'PASS', 'FAIL'),
       CONCAT(COUNT(*), ' booking(s) without log')
FROM bookings b
WHERE NOT EXISTS (SELECT 1 FROM booking_status_log l WHERE l.booking_id = b.booking_id);

-- summary
SELECT * FROM test_results;
SELECT outcome, COUNT(*) AS tests FROM test_results GROUP BY outcome;

DROP PROCEDURE sp_expect_error;
