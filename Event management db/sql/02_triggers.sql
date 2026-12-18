-- 02_triggers.sql: business rules as triggers
-- Run this after 01_schema.sql and before the sample data, because the
-- sample data needs the triggers to fill in the booking totals.
--
-- These are rules a CHECK constraint can't do, because they have to look at
-- other rows or other tables:
--   R1  tickets can only be sold for Published events
--   R2  a ticket type can't be sold beyond its quota
--   R3  an event can't sell more tickets than the venue holds
--   R4  bookings.total_amount always equals the sum of its tickets
--   R5  every booking status change goes into an audit log
--   R6  a session has to be inside its event's start/end time
--   R7  only tickets of Confirmed bookings can be checked in
--   R8  completed payments can't add up to more than the booking total
USE event_management;

DROP TRIGGER IF EXISTS trg_tickets_before_insert;
DROP TRIGGER IF EXISTS trg_tickets_after_insert;
DROP TRIGGER IF EXISTS trg_tickets_after_update;
DROP TRIGGER IF EXISTS trg_tickets_after_delete;
DROP TRIGGER IF EXISTS trg_bookings_after_insert;
DROP TRIGGER IF EXISTS trg_bookings_after_update;
DROP TRIGGER IF EXISTS trg_sessions_before_insert;
DROP TRIGGER IF EXISTS trg_sessions_before_update;
DROP TRIGGER IF EXISTS trg_check_ins_before_insert;
DROP TRIGGER IF EXISTS trg_payments_before_insert;

DELIMITER //

-- R1, R2, R3, plus default price and ticket code
CREATE TRIGGER trg_tickets_before_insert
BEFORE INSERT ON tickets
FOR EACH ROW
BEGIN
    DECLARE v_event_id INT;
    DECLARE v_event_status VARCHAR(20);
    DECLARE v_price DECIMAL(8,2);
    DECLARE v_quota INT;
    DECLARE v_capacity INT;
    DECLARE v_type_sold INT;
    DECLARE v_event_sold INT;

    SELECT tt.event_id, e.status, tt.price, tt.quota, v.capacity
    INTO v_event_id, v_event_status, v_price, v_quota, v_capacity
    FROM ticket_types tt
    JOIN events e ON e.event_id = tt.event_id
    JOIN venues v ON v.venue_id = e.venue_id
    WHERE tt.ticket_type_id = NEW.ticket_type_id;

    -- R1
    IF v_event_status <> 'Published' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tickets can only be sold for Published events';
    END IF;

    -- tickets in cancelled or refunded bookings don't count, their seats are free again
    SELECT COUNT(*) INTO v_type_sold
    FROM tickets t
    JOIN bookings b ON b.booking_id = t.booking_id
    WHERE t.ticket_type_id = NEW.ticket_type_id
      AND b.status NOT IN ('Cancelled','Refunded');

    -- R2
    IF v_type_sold >= v_quota THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket type is sold out (quota reached)';
    END IF;

    SELECT COUNT(*) INTO v_event_sold
    FROM tickets t
    JOIN ticket_types tt ON tt.ticket_type_id = t.ticket_type_id
    JOIN bookings b ON b.booking_id = t.booking_id
    WHERE tt.event_id = v_event_id
      AND b.status NOT IN ('Cancelled','Refunded');

    -- R3
    IF v_event_sold >= v_capacity THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Venue capacity reached for this event';
    END IF;

    -- if not given: use the current list price and make a random 12-char code
    IF NEW.price_paid IS NULL THEN
        SET NEW.price_paid = v_price;
    END IF;
    IF NEW.ticket_code IS NULL OR NEW.ticket_code = '' THEN
        SET NEW.ticket_code = CONCAT('T', UPPER(SUBSTRING(MD5(UUID()), 1, 11)));
    END IF;
END //

-- R4: keep bookings.total_amount in step with the tickets
CREATE TRIGGER trg_tickets_after_insert
AFTER INSERT ON tickets
FOR EACH ROW
BEGIN
    UPDATE bookings SET total_amount = total_amount + NEW.price_paid
    WHERE booking_id = NEW.booking_id;
END //

CREATE TRIGGER trg_tickets_after_update
AFTER UPDATE ON tickets
FOR EACH ROW
BEGIN
    IF NEW.price_paid <> OLD.price_paid OR NEW.booking_id <> OLD.booking_id THEN
        UPDATE bookings SET total_amount = total_amount - OLD.price_paid
        WHERE booking_id = OLD.booking_id;
        UPDATE bookings SET total_amount = total_amount + NEW.price_paid
        WHERE booking_id = NEW.booking_id;
    END IF;
END //

CREATE TRIGGER trg_tickets_after_delete
AFTER DELETE ON tickets
FOR EACH ROW
BEGIN
    UPDATE bookings SET total_amount = total_amount - OLD.price_paid
    WHERE booking_id = OLD.booking_id;
END //

-- R5: audit log
CREATE TRIGGER trg_bookings_after_insert
AFTER INSERT ON bookings
FOR EACH ROW
BEGIN
    INSERT INTO booking_status_log (booking_id, old_status, new_status, changed_by)
    VALUES (NEW.booking_id, NULL, NEW.status, CURRENT_USER());
END //

CREATE TRIGGER trg_bookings_after_update
AFTER UPDATE ON bookings
FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status THEN
        INSERT INTO booking_status_log (booking_id, old_status, new_status, changed_by)
        VALUES (NEW.booking_id, OLD.status, NEW.status, CURRENT_USER());
    END IF;
END //

-- R6: sessions have to fit inside the event (checked on insert and update)
CREATE TRIGGER trg_sessions_before_insert
BEFORE INSERT ON sessions
FOR EACH ROW
BEGIN
    IF NOT EXISTS (SELECT 1 FROM events e
                   WHERE e.event_id = NEW.event_id
                     AND NEW.start_time >= e.start_datetime
                     AND NEW.end_time <= e.end_datetime) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Session must be scheduled within the event start/end time';
    END IF;
END //

CREATE TRIGGER trg_sessions_before_update
BEFORE UPDATE ON sessions
FOR EACH ROW
BEGIN
    IF NOT EXISTS (SELECT 1 FROM events e
                   WHERE e.event_id = NEW.event_id
                     AND NEW.start_time >= e.start_datetime
                     AND NEW.end_time <= e.end_datetime) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Session must be scheduled within the event start/end time';
    END IF;
END //

-- R7: only tickets from confirmed bookings get in
CREATE TRIGGER trg_check_ins_before_insert
BEFORE INSERT ON check_ins
FOR EACH ROW
BEGIN
    DECLARE v_status VARCHAR(20);

    SELECT b.status INTO v_status
    FROM tickets t
    JOIN bookings b ON b.booking_id = t.booking_id
    WHERE t.ticket_id = NEW.ticket_id;

    IF v_status IS NULL OR v_status <> 'Confirmed' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in refused: booking is not Confirmed';
    END IF;
END //

-- R8: no paying more than the booking costs
CREATE TRIGGER trg_payments_before_insert
BEFORE INSERT ON payments
FOR EACH ROW
BEGIN
    DECLARE v_total DECIMAL(10,2);
    DECLARE v_paid DECIMAL(10,2);

    IF NEW.payment_status = 'Completed' THEN
        SELECT total_amount INTO v_total FROM bookings WHERE booking_id = NEW.booking_id;

        SELECT COALESCE(SUM(amount), 0) INTO v_paid
        FROM payments
        WHERE booking_id = NEW.booking_id AND payment_status = 'Completed';

        IF v_paid + NEW.amount > v_total THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment exceeds the outstanding booking amount';
        END IF;
    END IF;
END //

DELIMITER ;
