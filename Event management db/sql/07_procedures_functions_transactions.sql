-- 07_procedures_functions_transactions.sql
-- Stored functions, stored procedures and transactions.
--
-- Booking touches four tables (bookings, tickets, payments, ticket_types),
-- so it has to be atomic: either all of it is saved or none of it is. It also
-- has to cope with two customers buying the last ticket at the same moment,
-- which is what the SELECT ... FOR UPDATE row lock is for.
USE event_management;

DROP FUNCTION IF EXISTS fn_tickets_remaining;
DROP FUNCTION IF EXISTS fn_booking_balance;
DROP PROCEDURE IF EXISTS sp_book_tickets;
DROP PROCEDURE IF EXISTS sp_cancel_booking;
DROP PROCEDURE IF EXISTS sp_check_in;
DROP PROCEDURE IF EXISTS sp_event_report;

DELIMITER //

-- F1. tickets left for a ticket type (quota minus valid sold tickets)
CREATE FUNCTION fn_tickets_remaining(p_ticket_type_id INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_quota INT;
    DECLARE v_sold INT;

    SELECT quota INTO v_quota FROM ticket_types WHERE ticket_type_id = p_ticket_type_id;

    SELECT COUNT(*) INTO v_sold
    FROM tickets t
    JOIN bookings b ON b.booking_id = t.booking_id
    WHERE t.ticket_type_id = p_ticket_type_id
      AND b.status IN ('Confirmed','Pending');

    RETURN v_quota - v_sold;
END //

-- F2. what's still owed on a booking (total minus completed payments)
CREATE FUNCTION fn_booking_balance(p_booking_id INT)
RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(10,2);
    DECLARE v_paid DECIMAL(10,2);

    SELECT total_amount INTO v_total FROM bookings WHERE booking_id = p_booking_id;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid
    FROM payments
    WHERE booking_id = p_booking_id AND payment_status = 'Completed';

    RETURN v_total - v_paid;
END //


-- P1. book N tickets of one type and pay for them, all in one transaction.
-- Steps: lock the ticket type row, validate, create the booking, create the
-- tickets, take the payment, confirm the booking. If anything fails, the
-- whole thing is rolled back and p_message says why.
CREATE PROCEDURE sp_book_tickets(
    IN p_participant_id INT,
    IN p_ticket_type_id INT,
    IN p_quantity INT,
    IN p_payment_method VARCHAR(20),
    OUT p_booking_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE v_price DECIMAL(8,2);
    DECLARE v_sales_start DATETIME;
    DECLARE v_sales_end DATETIME;
    DECLARE v_remaining INT;
    DECLARE v_i INT DEFAULT 0;
    DECLARE v_name VARCHAR(101);
    DECLARE v_error VARCHAR(255);

    -- any SQL error (including SIGNALs from the triggers) undoes everything
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_error = MESSAGE_TEXT;
        ROLLBACK;
        SET p_booking_id = NULL;
        SET p_message = CONCAT('FAILED - rolled back: ', v_error);
    END;

    IF p_quantity IS NULL OR p_quantity < 1 OR p_quantity > 10 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Quantity must be between 1 and 10';
    END IF;

    START TRANSACTION;

    -- row lock: another session booking the same ticket type has to wait
    -- here until we COMMIT or ROLLBACK, so the last ticket can't be sold
    -- twice (no lost update / overselling)
    SELECT price, sales_start, sales_end
    INTO v_price, v_sales_start, v_sales_end
    FROM ticket_types
    WHERE ticket_type_id = p_ticket_type_id
    FOR UPDATE;

    IF v_price IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown ticket type';
    END IF;

    IF NOW() NOT BETWEEN v_sales_start AND v_sales_end THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket sales are closed for this ticket type';
    END IF;

    SET v_remaining = fn_tickets_remaining(p_ticket_type_id);
    IF v_remaining < p_quantity THEN
        SET v_error = CONCAT('Only ', v_remaining, ' ticket(s) left');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_error;
    END IF;

    SELECT CONCAT(first_name, ' ', last_name) INTO v_name
    FROM participants WHERE participant_id = p_participant_id;
    IF v_name IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown participant';
    END IF;

    INSERT INTO bookings (participant_id, booking_date, status)
    VALUES (p_participant_id, NOW(), 'Pending');
    SET p_booking_id = LAST_INSERT_ID();

    -- the BEFORE INSERT trigger fills in price_paid and ticket_code
    WHILE v_i < p_quantity DO
        INSERT INTO tickets (booking_id, ticket_type_id, ticket_code, attendee_name, price_paid)
        VALUES (p_booking_id, p_ticket_type_id, NULL, IF(v_i = 0, v_name, NULL), NULL);
        SET v_i = v_i + 1;
    END WHILE;

    IF v_price * p_quantity > 0 THEN
        INSERT INTO payments (booking_id, amount, payment_method, payment_status, transaction_ref)
        VALUES (p_booking_id, v_price * p_quantity, p_payment_method, 'Completed',
                CONCAT('TXN-', YEAR(NOW()), '-', LPAD(p_booking_id, 6, '0'), '-', p_ticket_type_id));
    END IF;

    UPDATE bookings SET status = 'Confirmed' WHERE booking_id = p_booking_id;

    COMMIT;
    SET p_message = CONCAT('OK - booking ', p_booking_id, ' confirmed, ',
                           p_quantity, ' ticket(s), total ', v_price * p_quantity, ' EUR');
END //


-- P2. cancel a booking and refund its payments (one transaction).
-- The seats free up by themselves because the quota check ignores tickets
-- in Cancelled bookings.
CREATE PROCEDURE sp_cancel_booking(
    IN p_booking_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE v_status VARCHAR(20);
    DECLARE v_used INT;
    DECLARE v_error VARCHAR(255);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_error = MESSAGE_TEXT;
        ROLLBACK;
        SET p_message = CONCAT('FAILED - rolled back: ', v_error);
    END;

    START TRANSACTION;

    SELECT status INTO v_status
    FROM bookings WHERE booking_id = p_booking_id
    FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Booking not found';
    ELSEIF v_status NOT IN ('Pending','Confirmed') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only Pending or Confirmed bookings can be cancelled';
    END IF;

    SELECT COUNT(*) INTO v_used
    FROM check_ins ci
    JOIN tickets t ON t.ticket_id = ci.ticket_id
    WHERE t.booking_id = p_booking_id;

    IF v_used > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tickets already used - cannot cancel';
    END IF;

    UPDATE payments SET payment_status = 'Refunded'
    WHERE booking_id = p_booking_id AND payment_status = 'Completed';

    UPDATE bookings SET status = 'Cancelled' WHERE booking_id = p_booking_id;

    COMMIT;
    SET p_message = CONCAT('OK - booking ', p_booking_id, ' cancelled and refunded');
END //


-- P3. door scanner: check a ticket in by its code
CREATE PROCEDURE sp_check_in(
    IN p_ticket_code CHAR(12),
    IN p_gate VARCHAR(20),
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE v_ticket_id INT;
    DECLARE v_error VARCHAR(255);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_error = MESSAGE_TEXT;
        SET p_message = CONCAT('DENIED: ', v_error);
    END;

    SELECT ticket_id INTO v_ticket_id FROM tickets WHERE ticket_code = p_ticket_code;
    IF v_ticket_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown ticket code';
    END IF;

    -- UNIQUE(ticket_id) stops a second scan, and the trigger stops tickets
    -- from bookings that aren't Confirmed
    INSERT INTO check_ins (ticket_id, gate) VALUES (v_ticket_id, p_gate);
    SET p_message = CONCAT('WELCOME - ticket ', p_ticket_code, ' checked in at ', p_gate);
END //


-- P4. report on one event for the organizer (gives back two result sets)
CREATE PROCEDURE sp_event_report(IN p_event_id INT)
BEGIN
    SELECT title, status, start_datetime, venue_name, capacity,
           tickets_sold, revenue_eur, capacity_used_pct
    FROM vw_event_sales_summary
    WHERE event_id = p_event_id;

    SELECT tt.type_name, tt.price, tt.quota,
           tt.quota - fn_tickets_remaining(tt.ticket_type_id) AS sold,
           fn_tickets_remaining(tt.ticket_type_id) AS remaining
    FROM ticket_types tt
    WHERE tt.event_id = p_event_id
    ORDER BY tt.price;
END //

DELIMITER ;


-- ---------- trying it out ----------

-- calling the function
SELECT tt.ticket_type_id, e.title, tt.type_name,
       fn_tickets_remaining(tt.ticket_type_id) AS remaining
FROM ticket_types tt
JOIN events e ON e.event_id = tt.event_id
WHERE e.status = 'Published'
ORDER BY remaining;

-- 1) a booking that works: participant 5 buys 2 Standard tickets for the
--    Berlin AI Summit 2027, which creates the booking, tickets and payment
SET @tt_ai_std = (SELECT ticket_type_id FROM ticket_types tt JOIN events e USING (event_id)
                  WHERE e.title = 'Berlin AI Summit 2027' AND tt.type_name = 'Standard');
CALL sp_book_tickets(5, @tt_ai_std, 2, 'PayPal', @booking, @msg);
SELECT @booking AS booking_id, @msg AS result;
SELECT * FROM tickets WHERE booking_id = @booking;
SELECT * FROM payments WHERE booking_id = @booking;
SELECT * FROM booking_status_log WHERE booking_id = @booking;

-- 2) a booking that fails and is rolled back: the 'VIP Table' for Potsdam
--    Spring Jazz is sold out. No half-finished booking is left behind.
SET @tt_vip = (SELECT ticket_type_id FROM ticket_types tt JOIN events e USING (event_id)
               WHERE e.title = 'Potsdam Spring Jazz' AND tt.type_name = 'VIP Table');
SELECT COUNT(*) INTO @bookings_before FROM bookings;
CALL sp_book_tickets(7, @tt_vip, 2, 'Credit Card', @booking2, @msg2);
SELECT @booking2 AS booking_id, @msg2 AS result,
       (SELECT COUNT(*) FROM bookings) - @bookings_before AS new_booking_rows;

-- 3) another rollback: ticket sales for a past event are closed
SET @tt_past = (SELECT MIN(ticket_type_id) FROM ticket_types WHERE event_id = 1);
CALL sp_book_tickets(7, @tt_past, 1, 'Credit Card', @booking3, @msg3);
SELECT @msg3 AS result;

-- 4) cancel the booking from step 1: the payment is refunded and the seats
--    go back on sale
SELECT fn_tickets_remaining(@tt_ai_std) AS remaining_before_cancel;
CALL sp_cancel_booking(@booking, @msg4);
SELECT @msg4 AS result, fn_tickets_remaining(@tt_ai_std) AS remaining_after_cancel;
SELECT payment_id, amount, payment_status FROM payments WHERE booking_id = @booking;

-- 5) door scanning: the first scan works, scanning the same code again is denied
CALL sp_book_tickets(9, @tt_ai_std, 1, 'Debit Card', @booking5, @msg5);
SET @code = (SELECT ticket_code FROM tickets WHERE booking_id = @booking5 LIMIT 1);
CALL sp_check_in(@code, 'Gate A', @scan1);
CALL sp_check_in(@code, 'Gate B', @scan2);
SELECT @scan1 AS first_scan, @scan2 AS second_scan;

-- 6) organizer report
CALL sp_event_report(8);


-- ---------- COMMIT, ROLLBACK and SAVEPOINT by hand ----------

-- T1. ROLLBACK: undo a bulk price change made by mistake
START TRANSACTION;
UPDATE ticket_types SET price = 0 WHERE event_id = 10;  -- oops
SELECT type_name, price FROM ticket_types WHERE event_id = 10;
ROLLBACK;
SELECT type_name, price FROM ticket_types WHERE event_id = 10;  -- prices are back

-- T2. SAVEPOINT: keep the first change, undo only the second one
START TRANSACTION;
UPDATE venues SET capacity = 320 WHERE venue_name = 'Lakeside Pavilion';
SAVEPOINT after_capacity_change;
UPDATE venues SET city = 'Unknown' WHERE venue_name = 'Lakeside Pavilion';  -- wrong
ROLLBACK TO SAVEPOINT after_capacity_change;
COMMIT;
SELECT venue_name, city, capacity FROM venues WHERE venue_name = 'Lakeside Pavilion';

-- T3. concurrency. Run this in two Workbench tabs to see the lock:
--   Tab 1: START TRANSACTION;
--          SELECT * FROM ticket_types WHERE ticket_type_id = @tt_ai_std FOR UPDATE;
--   Tab 2: CALL sp_book_tickets(10, @tt_ai_std, 1, 'PayPal', @b, @m);  -- waits...
--   Tab 1: COMMIT;   -- now Tab 2 carries on and checks availability again
