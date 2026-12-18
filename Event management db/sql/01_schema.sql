-- Event Management & Ticketing System
-- 01_schema.sql: creates the database and all 14 tables (MySQL 8.0+)

-- Notes:
--  * All tables are in 3NF: every non-key column depends only on the
--    primary key (worked through in docs/normalization.md).
--  * The integrity rules live in the database itself (PK, FK, UNIQUE,
--    NOT NULL, CHECK, ENUM, DEFAULT), so a buggy client can't skip them.
--  * Each foreign key has its own ON DELETE rule. RESTRICT keeps the
--    financial history safe, CASCADE removes rows that only make sense
--    together with their parent.

DROP DATABASE IF EXISTS event_management;
CREATE DATABASE event_management CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE event_management;


-- 1. venues: places where events are held.
-- The address is split into street / city / postal_code / country so each
-- value is atomic (1NF) and we can filter by city or country.
CREATE TABLE venues (
    venue_id INT AUTO_INCREMENT PRIMARY KEY,
    venue_name VARCHAR(100) NOT NULL,
    street VARCHAR(120) NOT NULL,
    city VARCHAR(60) NOT NULL,
    postal_code VARCHAR(12) NOT NULL,
    country VARCHAR(60) NOT NULL DEFAULT 'Germany',
    capacity INT NOT NULL,
    CONSTRAINT chk_venue_capacity CHECK (capacity > 0),
    CONSTRAINT uq_venue_name_city UNIQUE (venue_name, city)
);


-- 2. organizers: companies or people who run events
CREATE TABLE organizers (
    organizer_id INT AUTO_INCREMENT PRIMARY KEY,
    organizer_name VARCHAR(100) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    phone VARCHAR(20),
    website VARCHAR(150),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);


-- 3. categories, each with an optional parent category.
-- parent_category_id points back at this same table (unary / recursive
 -- relationship), e.g. "Rock & Pop" is a sub-category of "Music".
-- Categories get their own table so the description doesn't depend on the
-- event through the category (that would be a transitive dependency).
CREATE TABLE categories (
    category_id INT AUTO_INCREMENT PRIMARY KEY,
    category_name VARCHAR(50) NOT NULL UNIQUE,
    description VARCHAR(255),
    parent_category_id INT NULL,
    CONSTRAINT fk_category_parent FOREIGN KEY (parent_category_id)
        REFERENCES categories(category_id) ON DELETE SET NULL ON UPDATE CASCADE
);


-- 4. events: the main table, most other tables hang off it.
-- status is an ENUM so only these four values are allowed, and the CHECK
-- makes sure an event ends after it starts. A venue, organizer or category
-- that still has events can't be deleted (RESTRICT), so no event is ever
-- left pointing at nothing.
CREATE TABLE events (
    event_id INT AUTO_INCREMENT PRIMARY KEY,
    organizer_id INT NOT NULL,
    venue_id INT NOT NULL,
    category_id INT NOT NULL,
    title VARCHAR(150) NOT NULL,
    description TEXT,
    start_datetime DATETIME NOT NULL,
    end_datetime DATETIME NOT NULL,
    status ENUM('Draft','Published','Cancelled','Completed') NOT NULL DEFAULT 'Draft',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_event_dates CHECK (end_datetime > start_datetime),
    CONSTRAINT fk_event_organizer FOREIGN KEY (organizer_id)
        REFERENCES organizers(organizer_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_event_venue FOREIGN KEY (venue_id)
        REFERENCES venues(venue_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_event_category FOREIGN KEY (category_id)
        REFERENCES categories(category_id) ON DELETE RESTRICT ON UPDATE CASCADE
);


-- 5. speakers: performers and presenters
CREATE TABLE speakers (
    speaker_id INT AUTO_INCREMENT PRIMARY KEY,
    first_name VARCHAR(50) NOT NULL,
    last_name VARCHAR(50) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    organisation VARCHAR(100),
    bio VARCHAR(500)
);


-- 6. sessions: the agenda of an event.
-- A session means nothing without its event (weak entity), so deleting the
-- event deletes its sessions too.
CREATE TABLE sessions (
    session_id INT AUTO_INCREMENT PRIMARY KEY,
    event_id INT NOT NULL,
    session_title VARCHAR(150) NOT NULL,
    room VARCHAR(50),
    start_time DATETIME NOT NULL,
    end_time DATETIME NOT NULL,
    CONSTRAINT chk_session_times CHECK (end_time > start_time),
    CONSTRAINT fk_session_event FOREIGN KEY (event_id)
        REFERENCES events(event_id) ON DELETE CASCADE ON UPDATE CASCADE
);


-- 7. session_speakers: junction table for the many-to-many link between
-- sessions and speakers. The composite PK stops the same speaker being
--   added to one session twice. speaker_role depends on both key columns,
-- so the table is in 2NF/3NF.
CREATE TABLE session_speakers (
    session_id INT NOT NULL,
    speaker_id INT NOT NULL,
    speaker_role ENUM('Keynote','Presenter','Panelist','Host','Performer') NOT NULL DEFAULT 'Presenter',
    PRIMARY KEY (session_id, speaker_id),
    CONSTRAINT fk_ss_session FOREIGN KEY (session_id)
        REFERENCES sessions(session_id) ON DELETE CASCADE,
    CONSTRAINT fk_ss_speaker FOREIGN KEY (speaker_id)
        REFERENCES speakers(speaker_id) ON DELETE CASCADE
);


-- 8. ticket_types: the price levels of an event (Early Bird, VIP, ...).
-- quota = how many tickets of this type can be sold.
-- UNIQUE (event_id, type_name) means one event can't have two "VIP" types.
CREATE TABLE ticket_types (
    ticket_type_id INT AUTO_INCREMENT PRIMARY KEY,
    event_id INT NOT NULL,
    type_name VARCHAR(50) NOT NULL,
    price DECIMAL(8,2) NOT NULL,
    quota INT NOT NULL,
    sales_start DATETIME NOT NULL,
    sales_end DATETIME NOT NULL,
    CONSTRAINT chk_tt_price CHECK (price >= 0),
    CONSTRAINT chk_tt_quota CHECK (quota > 0),
    CONSTRAINT chk_tt_sales_window CHECK (sales_end > sales_start),
    CONSTRAINT uq_tt_event_name UNIQUE (event_id, type_name),
    CONSTRAINT fk_tt_event FOREIGN KEY (event_id)
        REFERENCES events(event_id) ON DELETE CASCADE ON UPDATE CASCADE
);


-- 9. participants: people who buy or hold tickets
CREATE TABLE participants (
    participant_id INT AUTO_INCREMENT PRIMARY KEY,
    first_name VARCHAR(50) NOT NULL,
    last_name VARCHAR(50) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    phone VARCHAR(20),
    date_of_birth DATE,
    city VARCHAR(60),
    registered_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_participant_email CHECK (email LIKE '%_@_%._%')
);


-- 10. bookings: one order by one participant (1:M).
-- total_amount is a derived value that is stored anyway. Only the ticket
-- triggers in 02_triggers.sql write to it, so it always matches the ticket
-- rows. It's stored because every payment and most reports need the total
-- (the trade-off is discussed in the report).
-- RESTRICT: a participant who has bookings can't be deleted, because the
-- financial history has to stay.
CREATE TABLE bookings (
    booking_id INT AUTO_INCREMENT PRIMARY KEY,
    participant_id INT NOT NULL,
    booking_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status ENUM('Pending','Confirmed','Cancelled','Refunded') NOT NULL DEFAULT 'Pending',
    total_amount DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    CONSTRAINT chk_booking_total CHECK (total_amount >= 0),
    CONSTRAINT fk_booking_participant FOREIGN KEY (participant_id)
        REFERENCES participants(participant_id) ON DELETE RESTRICT ON UPDATE CASCADE
);


-- 11. tickets: one row per admission ticket.
-- price_paid is copied from ticket_types when the ticket is bought, so a
-- later price change doesn't rewrite old sales. It's a fact about the sale
-- itself, not a transitive dependency.
CREATE TABLE tickets (
    ticket_id INT AUTO_INCREMENT PRIMARY KEY,
    booking_id INT NOT NULL,
    ticket_type_id INT NOT NULL,
    ticket_code CHAR(12) NOT NULL UNIQUE,
    attendee_name VARCHAR(100),
    price_paid DECIMAL(8,2) NOT NULL,
    CONSTRAINT chk_ticket_price CHECK (price_paid >= 0),
    CONSTRAINT fk_ticket_booking FOREIGN KEY (booking_id)
        REFERENCES bookings(booking_id) ON DELETE CASCADE,
    CONSTRAINT fk_ticket_type FOREIGN KEY (ticket_type_id)
        REFERENCES ticket_types(ticket_type_id) ON DELETE RESTRICT
);


-- 12. payments: a booking can have several payment attempts (1:M), for
-- example a card payment that fails and then one that goes through.
CREATE TABLE payments (
    payment_id INT AUTO_INCREMENT PRIMARY KEY,
    booking_id INT NOT NULL,
    amount DECIMAL(10,2) NOT NULL,
    payment_method ENUM('Credit Card','Debit Card','PayPal','Bank Transfer','Cash') NOT NULL,
    payment_status ENUM('Completed','Failed','Refunded') NOT NULL DEFAULT 'Completed',
    payment_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    transaction_ref VARCHAR(30) NOT NULL UNIQUE,
    CONSTRAINT chk_payment_amount CHECK (amount > 0),
    CONSTRAINT fk_payment_booking FOREIGN KEY (booking_id)
        REFERENCES bookings(booking_id) ON DELETE RESTRICT
);


-- 13. check_ins: ticket scans at the door.
-- ticket_id is UNIQUE, which makes this 1:1 with tickets, so a ticket can
-- only be scanned once. It's a separate table because most tickets haven't
-- been scanned yet and the columns would be mostly NULL inside tickets.
CREATE TABLE check_ins (
    check_in_id INT AUTO_INCREMENT PRIMARY KEY,
    ticket_id INT NOT NULL UNIQUE,
    checked_in_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    gate VARCHAR(20) NOT NULL,
    CONSTRAINT fk_checkin_ticket FOREIGN KEY (ticket_id)
        REFERENCES tickets(ticket_id) ON DELETE CASCADE
);


-- 14. booking_status_log: a trigger adds a row every time a booking changes
-- status (who changed it, to what, and when). Handy for disputes and refunds.
CREATE TABLE booking_status_log (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    booking_id INT NOT NULL,
    old_status VARCHAR(20),
    new_status VARCHAR(20) NOT NULL,
    changed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    changed_by VARCHAR(100) NOT NULL
);
