"""
Generates sql/03_sample_data.sql for the Event Management & Ticketing DB.

The data is synthetic (written for this project, no external dataset):
fixed "master" data (venues, organizers, categories, events, speakers,
sessions, ticket types, participants) is listed by hand below, and the
transactional data (bookings, tickets, payments, check-ins) is produced
with a fixed random seed so every run gives exactly the same SQL file.

Usage:  python scripts/generate_sample_data.py
"""
import hashlib
import random
from datetime import datetime, timedelta
from pathlib import Path

random.seed(2026)
TODAY = datetime(2026, 12, 17, 23, 59)
OUT = Path(__file__).resolve().parent.parent / "sql" / "03_sample_data.sql"


def q(v):
    """Format a Python value as a SQL literal."""
    if v is None:
        return "NULL"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, datetime):
        return f"'{v:%Y-%m-%d %H:%M:%S}'"
    return "'" + str(v).replace("'", "''") + "'"


def insert(table, cols, rows):
    lines = [f"INSERT INTO {table} ({', '.join(cols)}) VALUES"]
    body = [f"    ({', '.join(q(v) for v in r)})" for r in rows]
    return "\n".join(lines) + "\n" + ",\n".join(body) + ";\n"


D = datetime.fromisoformat

# ------------------------------------------------------------ master data
venues = [
    # venue_name, street, city, postal_code, country, capacity
    ("Spreeside Congress Hall", "Alexanderstrasse 11", "Berlin", "10178", "Germany", 1200),
    ("Lakeside Pavilion", "Am Kanal 4", "Potsdam", "14467", "Germany", 300),
    ("Expo Forum Hannover", "Messeweg 2", "Hannover", "30521", "Germany", 2000),
    ("Harbour Arena", "Kaiserkai 21", "Hamburg", "20457", "Germany", 800),
    ("Isar Tech Loft", "Sendlinger Strasse 9", "Munich", "80331", "Germany", 150),
    ("Riverside Theatre", "Rheinufer 15", "Cologne", "50667", "Germany", 500),
]

organizers = [
    ("Spree Events GmbH", "info@spree-events.example", "+49 30 1234567", "https://spree-events.example"),
    ("TechMeet Europe", "hello@techmeet.example", "+49 511 998877", "https://techmeet.example"),
    ("Nordlicht Music", "booking@nordlicht.example", "+49 40 445566", "https://nordlicht.example"),
    ("Startup Hub Berlin", "team@startuphub.example", "+49 30 7654321", None),
    ("Culture Collective e.V.", "office@culturecollective.example", "+49 221 332211", None),
]

categories = [
    # name, description, parent (1-based index or None)
    ("Music", "Live music events of all genres", None),
    ("Technology", "Conferences and meetups about technology", None),
    ("Business", "Networking, entrepreneurship and management", None),
    ("Arts & Culture", "Theatre, classical music and exhibitions", None),
    ("Rock & Pop", "Rock, indie and pop concerts", 1),
    ("Jazz", "Jazz and blues concerts", 1),
    ("AI & Data", "Artificial intelligence, data science and analytics", 2),
    ("Web & Cloud", "Web development, cloud and DevOps", 2),
    ("Startup Pitch", "Founders pitching to investors", 3),
    ("Workshop", "Hands-on training sessions", 2),
]

# title, organizer, venue, category, start, end, final_status, description
events = [
    ("Berlin AI Summit 2026", 2, 1, 7, "2026-03-12 09:00", "2026-03-13 18:00", "Completed",
     "Two-day summit on applied machine learning and responsible AI."),
    ("Spree Jazz Night", 3, 2, 6, "2026-04-18 19:00", "2026-04-18 23:00", "Completed",
     "An evening of modern jazz by the lake."),
    ("Web Dev Days Hannover", 2, 3, 8, "2026-05-20 09:00", "2026-05-21 17:00", "Completed",
     "Frontend, backend and cloud talks for web developers."),
    ("Harbour Rock Festival", 3, 4, 5, "2026-07-04 14:00", "2026-07-04 23:30", "Completed",
     "Open-air rock festival at the harbour."),
    ("Startup Pitch Night Munich", 4, 5, 9, "2026-09-10 18:00", "2026-09-10 22:00", "Completed",
     "Ten start-ups, five minutes each, one jury."),
    ("Data Engineering Workshop", 2, 5, 10, "2026-10-15 09:00", "2026-10-15 17:00", "Completed",
     "Hands-on SQL, pipelines and data modelling workshop."),
    ("Winter Classical Gala", 5, 6, 4, "2026-12-05 19:30", "2026-12-05 22:30", "Cancelled",
     "Orchestral gala evening (cancelled due to venue renovation)."),
    ("Berlin AI Summit 2027", 2, 1, 7, "2027-03-11 09:00", "2027-03-12 18:00", "Published",
     "Third edition of the Berlin AI Summit."),
    ("Potsdam Spring Jazz", 3, 2, 6, "2027-04-24 19:00", "2027-04-24 23:00", "Published",
     "Spring jazz concert with limited VIP tables."),
    ("Cloud & DevOps Conference", 2, 3, 8, "2027-05-19 09:00", "2027-05-20 17:00", "Published",
     "Kubernetes, CI/CD and platform engineering."),
    ("Founders Forum Berlin", 4, 1, 3, "2027-02-20 10:00", "2027-02-20 18:00", "Published",
     "Networking day for founders and investors."),
    ("Summer Rock Open Air", 3, 4, 5, "2027-07-03 14:00", "2027-07-03 23:30", "Draft",
     "Line-up to be announced."),
]

# event index (1-based) -> list of (type_name, price, quota)
ticket_types = {
    1: [("Early Bird", 199.00, 150), ("Standard", 299.00, 600), ("VIP", 499.00, 50)],
    2: [("Standard", 35.00, 250), ("VIP Table", 80.00, 20)],
    3: [("Standard", 149.00, 1500), ("Student", 49.00, 300)],
    4: [("General Admission", 59.00, 700), ("Backstage", 149.00, 30)],
    5: [("Visitor", 15.00, 120), ("Investor", 0.00, 20)],
    6: [("Workshop Seat", 249.00, 30)],
    7: [("Standard", 45.00, 400), ("Premium", 90.00, 80)],
    8: [("Early Bird", 219.00, 200), ("Standard", 319.00, 700), ("VIP", 549.00, 60)],
    9: [("Standard", 39.00, 250), ("VIP Table", 95.00, 4)],
    10: [("Standard", 179.00, 1500), ("Student", 59.00, 300)],
    11: [("Founder", 25.00, 500), ("Investor", 0.00, 80)],
    12: [("General Admission", 65.00, 700)],
}

speakers = [
    ("Lena", "Hoffmann", "lena.hoffmann@speakers.example", "TU Berlin", "Professor of machine learning."),
    ("Arjun", "Mehta", "arjun.mehta@speakers.example", "DataWorks AG", "Head of data platform."),
    ("Sofia", "Rossi", "sofia.rossi@speakers.example", "Freelance", "Jazz pianist and composer."),
    ("Jonas", "Becker", "jonas.becker@speakers.example", "CloudNative GmbH", "Kubernetes maintainer."),
    ("Amira", "Haddad", "amira.haddad@speakers.example", "Ethics Lab", "Researcher in responsible AI."),
    ("Tom", "Schneider", "tom.schneider@speakers.example", "The Harbour Lights", "Lead singer."),
    ("Mei", "Chen", "mei.chen@speakers.example", "Seedstage Ventures", "Venture capital partner."),
    ("Felix", "Wagner", "felix.wagner@speakers.example", "WebCraft", "Frontend architect."),
    ("Grace", "Okafor", "grace.okafor@speakers.example", "Lagos Jazz Quartet", "Saxophonist."),
    ("David", "Klein", "david.klein@speakers.example", "SQL Academy", "Database trainer."),
    ("Nora", "Lindqvist", "nora.lindqvist@speakers.example", "Nordic Strings", "Violinist and conductor."),
    ("Paul", "Fischer", "paul.fischer@speakers.example", "Founders Network", "Serial entrepreneur."),
]

# event, title, room, start, end, [(speaker, role)]
sessions = [
    (1, "Opening Keynote: AI in 2026", "Main Hall", "2026-03-12 09:30", "2026-03-12 10:30", [(1, "Keynote")]),
    (1, "Building Data Platforms", "Room A", "2026-03-12 11:00", "2026-03-12 12:00", [(2, "Presenter")]),
    (1, "Panel: Responsible AI", "Main Hall", "2026-03-13 14:00", "2026-03-13 15:30",
     [(5, "Panelist"), (1, "Panelist"), (2, "Host")]),
    (2, "Sofia Rossi Trio", "Stage", "2026-04-18 19:30", "2026-04-18 21:00", [(3, "Performer")]),
    (2, "Late Set: Grace Okafor", "Stage", "2026-04-18 21:30", "2026-04-18 23:00", [(9, "Performer")]),
    (3, "Modern Frontend Architecture", "Hall 1", "2026-05-20 10:00", "2026-05-20 11:00", [(8, "Keynote")]),
    (3, "Kubernetes for Web Teams", "Hall 2", "2026-05-21 13:00", "2026-05-21 14:00", [(4, "Presenter")]),
    (4, "The Harbour Lights Live", "Main Stage", "2026-07-04 20:00", "2026-07-04 22:00", [(6, "Performer")]),
    (5, "Pitch Round 1", "Loft", "2026-09-10 18:30", "2026-09-10 20:00", [(7, "Host"), (12, "Panelist")]),
    (6, "SQL & Data Modelling Lab", "Lab", "2026-10-15 09:30", "2026-10-15 12:30", [(10, "Presenter")]),
    (6, "Pipelines in Practice", "Lab", "2026-10-15 13:30", "2026-10-15 16:30", [(2, "Presenter"), (10, "Host")]),
    (7, "Nordic Winter Symphony", "Theatre", "2026-12-05 19:30", "2026-12-05 21:30", [(11, "Performer")]),
    (8, "Keynote: The Next Wave of AI", "Main Hall", "2027-03-11 09:30", "2027-03-11 10:30", [(1, "Keynote")]),
    (8, "AI Regulation Workshop", "Room B", "2027-03-11 13:00", "2027-03-11 15:00", [(5, "Presenter")]),
    (8, "Data Teams Panel", "Main Hall", "2027-03-12 11:00", "2027-03-12 12:30",
     [(2, "Panelist"), (10, "Panelist"), (1, "Host")]),
    (9, "Spring Session", "Stage", "2027-04-24 19:30", "2027-04-24 21:00", [(3, "Performer"), (9, "Performer")]),
    (10, "Platform Engineering Keynote", "Hall 1", "2027-05-19 09:30", "2027-05-19 10:30", [(4, "Keynote")]),
    (10, "CI/CD at Scale", "Hall 2", "2027-05-20 11:00", "2027-05-20 12:00", [(8, "Presenter")]),
    (11, "Fundraising Fireside Chat", "Main Hall", "2027-02-20 11:00", "2027-02-20 12:00", [(7, "Host"), (12, "Keynote")]),
]

first_names = ["Anna", "Ben", "Clara", "David", "Elif", "Finn", "Greta", "Hassan", "Ida", "Jan",
               "Katarina", "Leon", "Mia", "Noah", "Olga", "Pavel", "Quinn", "Rosa", "Samir", "Tara",
               "Umut", "Vera", "Willem", "Xenia", "Yusuf", "Zoe", "Aylin", "Bruno", "Chiara", "Dario",
               "Emma", "Farah", "Georg", "Hannah", "Igor", "Julia", "Kofi", "Lara", "Marek", "Nina"]
last_names = ["Schmidt", "Mueller", "Weber", "Yilmaz", "Kowalski", "Nguyen", "Silva", "Novak", "Meyer", "Wolf",
              "Popescu", "Ivanova", "Kaya", "Garcia", "Jensen", "Richter", "Moreau", "Bauer", "Khan", "Lange",
              "Demir", "Horvat", "Vogel", "Santos", "Brandt", "Petrov", "Sommer", "Costa", "Ali", "Zimmer",
              "Fuchs", "Rahman", "Krause", "Ortiz", "Hartmann", "Smirnov", "Mensah", "Keller", "Lewandowski", "Ng"]
cities = ["Berlin", "Potsdam", "Hamburg", "Hannover", "Munich", "Cologne", "Leipzig", "Dresden"]

participants = []
for i in range(40):
    fn, ln = first_names[i], last_names[i]
    dob = datetime(1970, 1, 1) + timedelta(days=random.randint(0, 365 * 36))
    reg = datetime(2025, 6, 1) + timedelta(days=random.randint(0, 420), hours=random.randint(8, 21))
    participants.append((fn, ln, f"{fn.lower()}.{ln.lower()}@mail.example",
                         f"+49 1{random.randint(50, 79)} {random.randint(1000000, 9999999)}",
                         dob.date().isoformat(), random.choice(cities), reg))

# ------------------------------------------------- ticket type rows + ids
tt_rows, tt_index = [], {}   # tt_index[event] -> [(tt_id, name, price, quota)]
tt_id = 0
for ev, types in ticket_types.items():
    start = D(events[ev - 1][4])
    sales_start = start - timedelta(days=180)   # sales open ~6 months before
    for name, price, quota in types:
        tt_id += 1
        tt_rows.append((ev, name, price, quota, sales_start, start))
        tt_index.setdefault(ev, []).append((tt_id, name, price, quota))

# ------------------------------------------------- transactional data
bookings, tickets, payments, check_ins = [], [], [], []
status_updates = {"Confirmed": [], "Cancelled": [], "Refunded": []}
sold = {}  # tt_id -> count (only for non-cancelled bookings)
reg_dates = {i + 1: p[6] for i, p in enumerate(participants)}


def code(n):
    return "T" + hashlib.md5(f"ticket-{n}".encode()).hexdigest()[:11].upper()


# how many bookings per event (draft event 12 gets none)
plan = {1: 9, 2: 6, 3: 7, 4: 8, 5: 5, 6: 4, 7: 4, 8: 8, 9: 6, 10: 5, 11: 5}
booking_id = ticket_id = payment_id = 0

for ev, n_bookings in plan.items():
    ev_start = D(events[ev - 1][4])
    final_status = events[ev - 1][6]
    for _ in range(n_bookings):
        pid = random.randint(1, 40)
        window_start = max(ev_start - timedelta(days=110), reg_dates[pid])
        window_end = min(ev_start - timedelta(days=1), TODAY)
        if window_end <= window_start:
            window_start = window_end - timedelta(days=5)
        span = int((window_end - window_start).total_seconds())
        bdate = window_start + timedelta(seconds=random.randint(0, span))
        bdate = bdate.replace(second=0, microsecond=0)

        # decide the booking outcome
        if final_status == "Cancelled":
            outcome = "Refunded"
        elif final_status == "Completed":
            outcome = random.choices(["Confirmed", "Cancelled"], [9, 1])[0]
        else:
            outcome = random.choices(["Confirmed", "Pending", "Cancelled"], [7, 2, 1])[0]

        # choose ticket lines, respecting quotas
        lines = []
        types = tt_index[ev]
        for _ in range(random.choice([1, 1, 1, 2])):
            t = random.choice(types)
            qty = random.choice([1, 1, 2, 2, 3, 4])
            for _ in range(qty):
                if outcome in ("Cancelled", "Refunded") or sold.get(t[0], 0) < t[3]:
                    lines.append(t)
                    if outcome not in ("Cancelled", "Refunded"):
                        sold[t[0]] = sold.get(t[0], 0) + 1
        if not lines:
            continue

        booking_id += 1
        bookings.append((pid, bdate))
        if outcome != "Pending":
            status_updates[outcome].append(booking_id)

        total = 0.0
        p = participants[pid - 1]
        for j, t in enumerate(lines):
            ticket_id += 1
            attendee = f"{p[0]} {p[1]}" if j == 0 else \
                f"{random.choice(first_names)} {random.choice(last_names)}"
            tickets.append((booking_id, t[0], code(ticket_id), attendee, t[2]))
            total += t[2]
            # check-ins for completed events
            if final_status == "Completed" and outcome == "Confirmed" and random.random() < 0.85:
                scan = ev_start + timedelta(minutes=random.randint(-45, 60))
                check_ins.append((ticket_id, scan, random.choice(["Gate A", "Gate B", "Main Entrance"])))

        method = random.choice(["Credit Card", "Debit Card", "PayPal", "Bank Transfer"])
        pay_date = bdate + timedelta(minutes=random.randint(1, 30))
        if total > 0 and outcome != "Pending":
            if random.random() < 0.15:   # a failed attempt first
                payment_id += 1
                payments.append((booking_id, round(total, 2), "Credit Card", "Failed", pay_date,
                                 f"TXN-{pay_date:%Y}-{payment_id:06d}"))
                pay_date += timedelta(minutes=3)
            payment_id += 1
            pay_status = "Completed" if outcome == "Confirmed" else "Refunded"
            payments.append((booking_id, round(total, 2), method, pay_status, pay_date,
                             f"TXN-{pay_date:%Y}-{payment_id:06d}"))

# ------------------------------------------------------------ write file
sql = []
sql.append("""-- 03_sample_data.sql: made-up sample data
-- Generated by scripts/generate_sample_data.py (fixed seed), so edit the
-- script rather than this file. Run after 01_schema.sql and 02_triggers.sql.
--
-- The rows go in the same order things happen in real life, so none of the
-- triggers complain:
--   1. master data; events go in as 'Published' (or 'Draft')
--   2. bookings as 'Pending', then their tickets (the triggers work out the
--      booking totals and check quota and capacity)
--   3. bookings move to Confirmed / Cancelled / Refunded (each change is logged)
--   4. payments and door check-ins
--   5. past events are set to 'Completed', and one event to 'Cancelled'
USE event_management;
SET NAMES utf8mb4;
""")
sql.append(insert("venues", ["venue_name", "street", "city", "postal_code", "country", "capacity"], venues))
sql.append(insert("organizers", ["organizer_name", "email", "phone", "website"], organizers))
sql.append("-- parents first (parent_category_id NULL), then children\n")
sql.append(insert("categories", ["category_name", "description", "parent_category_id"], categories))
sql.append(insert("events", ["title", "organizer_id", "venue_id", "category_id", "start_datetime",
                             "end_datetime", "status", "description"],
                  [(e[0], e[1], e[2], e[3], D(e[4]), D(e[5]),
                    "Draft" if e[6] == "Draft" else "Published", e[7]) for e in events]))
sql.append(insert("speakers", ["first_name", "last_name", "email", "organisation", "bio"], speakers))
sql.append(insert("sessions", ["event_id", "session_title", "room", "start_time", "end_time"],
                  [(s[0], s[1], s[2], D(s[3]), D(s[4])) for s in sessions]))
sql.append(insert("session_speakers", ["session_id", "speaker_id", "speaker_role"],
                  [(i + 1, sp, role) for i, s in enumerate(sessions) for sp, role in s[5]]))
sql.append(insert("ticket_types", ["event_id", "type_name", "price", "quota", "sales_start", "sales_end"],
                  tt_rows))
sql.append(insert("participants", ["first_name", "last_name", "email", "phone", "date_of_birth",
                                   "city", "registered_at"], participants))
sql.append("-- bookings start as 'Pending', the ticket triggers fill in the totals\n")
sql.append(insert("bookings", ["participant_id", "booking_date", "status"],
                  [(b[0], b[1], "Pending") for b in bookings]))
sql.append(insert("tickets", ["booking_id", "ticket_type_id", "ticket_code", "attendee_name", "price_paid"],
                  tickets))
sql.append("-- each status change is logged in booking_status_log by a trigger\n")
for st, ids in status_updates.items():
    if ids:
        sql.append(f"UPDATE bookings SET status = '{st}' WHERE booking_id IN ({', '.join(map(str, ids))});\n")
sql.append("\n" + insert("payments", ["booking_id", "amount", "payment_method", "payment_status",
                                      "payment_date", "transaction_ref"], payments))
sql.append(insert("check_ins", ["ticket_id", "checked_in_at", "gate"], check_ins))
done = [i + 1 for i, e in enumerate(events) if e[6] == "Completed"]
canc = [i + 1 for i, e in enumerate(events) if e[6] == "Cancelled"]
sql.append(f"-- past events are finished, and one event was cancelled\n")
sql.append(f"UPDATE events SET status = 'Completed' WHERE event_id IN ({', '.join(map(str, done))});\n")
sql.append(f"UPDATE events SET status = 'Cancelled' WHERE event_id IN ({', '.join(map(str, canc))});\n")

OUT.write_text("\n".join(sql), encoding="utf-8")
print(f"wrote {OUT}  bookings={len(bookings)} tickets={len(tickets)} "
      f"payments={len(payments)} check_ins={len(check_ins)}")
