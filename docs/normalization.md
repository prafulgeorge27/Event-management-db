# Normalization of the Event Management & Ticketing Database

This walks through how I got from the kind of spreadsheet a small event
company would start with to the final schema, one normal form at a time
(1NF, 2NF, 3NF, BCNF).

## 0. Starting point: one unnormalized booking sheet

| booking_id | participant | participant_email | event | event_date | venue | venue_city | venue_capacity | category | category_desc | tickets | payment |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Anna Schmidt | anna@… | Berlin AI Summit | 2026-03-12 | Spreeside Congress Hall | Berlin | 1200 | AI & Data | Artificial intelligence… | "2x Standard 299, 1x VIP 499" | "Card 1097.00" |
| 2 | Ben Mueller | ben@… | Berlin AI Summit | 2026-03-12 | Spreeside Congress Hall | Berlin | 1200 | AI & Data | Artificial intelligence… | "1x Early Bird 199" | "PayPal 199.00" |

The anomalies (as defined in the module):

* **Insertion anomaly:** you can't store a new venue or event until somebody books a ticket.
* **Update anomaly:** if a venue's capacity changes, every booking row for every event at that venue has to be updated.
* **Deletion anomaly:** deleting the only booking for an event also deletes everything we know about the event and the venue.

## 1. First Normal Form (1NF): atomic values, no repeating groups

* `tickets` ("2x Standard 299, 1x VIP 499") is a repeating group, so it becomes one row **per ticket**.
* `payment` mixes the method and the amount, so it's split into separate columns. A booking can have several payment attempts, so those go in separate rows.
* `participant` (full name) becomes `first_name` and `last_name`; the venue address becomes `street`, `city`, `postal_code` and `country`.

Result: `BOOKING_LINE(booking_id, ticket_no, participant_first, participant_last, participant_email, event_title, event_start, venue_name, venue_city, venue_capacity, category_name, category_desc, ticket_type, price)` with the key **(booking_id, ticket_no)**.

## 2. Second Normal Form (2NF): no partial dependencies

The key is now (booking_id, ticket_no):

* `booking_id → participant_first, participant_last, participant_email, booking_date`. These depend on only part of the key.
* The ticket columns (`ticket_type`, `price`, event…) depend on the whole key.

So the table is split into:

* `BOOKINGS(booking_id, participant…, booking_date, status)`
* `TICKETS(ticket_id, booking_id, ticket_type, price_paid, event…, venue…, category…)`

## 3. Third Normal Form (3NF): no transitive dependencies

The transitive dependencies that are left, and the table that fixes each one:

| Transitive dependency | New table |
|---|---|
| booking_id → participant_email → first_name, last_name, phone | `PARTICIPANTS` |
| ticket_id → ticket_type → price, quota, event | `TICKET_TYPES` |
| ticket_type → event_id → title, start/end, venue, category, organizer | `EVENTS` |
| event_id → venue_id → venue_name, city, capacity | `VENUES` |
| event_id → category_id → category_name, description | `CATEGORIES` |
| event_id → organizer_id → organizer_name, email | `ORGANIZERS` |
| booking_id → payment attempts | `PAYMENTS` |

The many-to-many link between sessions and speakers goes through the junction
table `SESSION_SPEAKERS(session_id, speaker_id, speaker_role)`. `speaker_role`
depends on the whole composite key, so this table is in 2NF/3NF too.

## 4. BCNF check

In every table, the only determinants are candidate keys:

* `participants`: `participant_id` and `email` (both candidate keys).
* `ticket_types`: `ticket_type_id` and `(event_id, type_name)` (both candidate keys; the second is enforced with `UNIQUE`).
* `check_ins`: `check_in_id` and `ticket_id` (UNIQUE, which makes it 1:1 with tickets).
* `venues`: `venue_id` and `(venue_name, city)`.

No non-key attribute determines another attribute, so the schema is in **BCNF**.

## 5. Two exceptions I made on purpose

| Column | Why it looks redundant | Why I kept it |
|---|---|---|
| `tickets.price_paid` | It could be looked up from `ticket_types.price` | It's a **historical fact** about the sale. Prices change (see U2 in 04_crud_operations.sql), and old sales have to keep the price that was actually paid. Over time it isn't functionally dependent on `ticket_type_id`. |
| `bookings.total_amount` | It's derived: `SUM(tickets.price_paid)` | Every payment check, report and view reads it. **Only triggers change it** (insert/update/delete on tickets), and test R4 in 09_tests.sql checks that it's always in sync. It's a controlled bit of denormalisation to make reads faster. |
