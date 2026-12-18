"""
Draws the ER diagram (docs/ERD.png and docs/ERD.svg) of the Event
Management & Ticketing database. Entities are boxes listing their
attributes (PK = primary key, FK = foreign key, UQ = unique); relationships
are lines labelled with their cardinality (1, M) and name.

Usage:  python scripts/draw_erd.py      (needs matplotlib)
"""
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

OUT = Path(__file__).resolve().parent.parent / "docs"
ROW = 0.36      # height of one attribute line
W = 3.6         # box width

entities = {
    # name: (x, y_top, [attributes])
    "ORGANIZERS": (0.0, 22.0, ["PK organizer_id", "organizer_name", "UQ email", "phone", "website", "created_at"]),
    "VENUES": (0.0, 15.6, ["PK venue_id", "venue_name", "street", "city", "postal_code", "country", "capacity"]),
    "CATEGORIES": (0.0, 8.4, ["PK category_id", "UQ category_name", "description", "FK parent_category_id"]),
    "EVENTS": (5.4, 17.0, ["PK event_id", "FK organizer_id", "FK venue_id", "FK category_id", "title",
                           "description", "start_datetime", "end_datetime", "status"]),
    "SESSIONS": (10.8, 22.0, ["PK session_id", "FK event_id", "session_title", "room", "start_time", "end_time"]),
    "SESSION_SPEAKERS": (16.2, 22.0, ["PK,FK session_id", "PK,FK speaker_id", "speaker_role"]),
    "SPEAKERS": (21.6, 22.0, ["PK speaker_id", "first_name", "last_name", "UQ email", "organisation", "bio"]),
    "TICKET_TYPES": (10.8, 13.4, ["PK ticket_type_id", "FK event_id", "type_name", "price", "quota",
                                  "sales_start", "sales_end"]),
    "TICKETS": (16.2, 13.4, ["PK ticket_id", "FK booking_id", "FK ticket_type_id", "UQ ticket_code",
                             "attendee_name", "price_paid"]),
    "CHECK_INS": (16.2, 6.6, ["PK check_in_id", "FK,UQ ticket_id", "checked_in_at", "gate"]),
    "BOOKINGS": (21.6, 13.4, ["PK booking_id", "FK participant_id", "booking_date", "status", "total_amount"]),
    "PARTICIPANTS": (21.6, 6.6, ["PK participant_id", "first_name", "last_name", "UQ email", "phone",
                                 "date_of_birth", "city", "registered_at"]),
    "PAYMENTS": (27.0, 13.4, ["PK payment_id", "FK booking_id", "amount", "payment_method",
                              "payment_status", "payment_date", "UQ transaction_ref"]),
    "BOOKING_STATUS_LOG": (27.0, 6.6, ["PK log_id", "booking_id", "old_status", "new_status",
                                       "changed_at", "changed_by"]),
}

# (one side, many side, label, one-card, many-card)
relationships = [
    ("ORGANIZERS", "EVENTS", "organises", "1", "M"),
    ("VENUES", "EVENTS", "hosts", "1", "M"),
    ("CATEGORIES", "EVENTS", "classifies", "1", "M"),
    ("EVENTS", "SESSIONS", "has agenda", "1", "M"),
    ("SESSIONS", "SESSION_SPEAKERS", "", "1", "M"),
    ("SPEAKERS", "SESSION_SPEAKERS", "", "1", "M"),
    ("EVENTS", "TICKET_TYPES", "offers", "1", "M"),
    ("TICKET_TYPES", "TICKETS", "of type", "1", "M"),
    ("BOOKINGS", "TICKETS", "contains", "1", "M"),
    ("TICKETS", "CHECK_INS", "used by", "1", "0..1"),
    ("PARTICIPANTS", "BOOKINGS", "places", "1", "M"),
    ("BOOKINGS", "PAYMENTS", "paid by", "1", "M"),
    ("BOOKINGS", "BOOKING_STATUS_LOG", "audited (trigger)", "1", "M"),
]


def box(name):
    x, top, attrs = entities[name]
    h = ROW * (len(attrs) + 1.3)
    return x, top - h, W, h


def edge_point(name, tx, ty):
    """Point where the line from the box centre towards (tx, ty) leaves the box."""
    x, y, w, h = box(name)
    cx, cy = x + w / 2, y + h / 2
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return cx, cy
    sx = (w / 2) / abs(dx) if dx else float("inf")
    sy = (h / 2) / abs(dy) if dy else float("inf")
    s = min(sx, sy)
    return cx + dx * s, cy + dy * s


fig, ax = plt.subplots(figsize=(22, 13))
ax.set_xlim(-0.5, 31.0)
ax.set_ylim(2.5, 22.6)
ax.axis("off")

# relationships first (under the boxes)
for one, many, label, c1, c2 in relationships:
    x1, y1, w1, h1 = box(one)
    x2, y2, w2, h2 = box(many)
    c1x, c1y = x1 + w1 / 2, y1 + h1 / 2
    c2x, c2y = x2 + w2 / 2, y2 + h2 / 2
    p1 = edge_point(one, c2x, c2y)
    p2 = edge_point(many, c1x, c1y)
    ax.plot([p1[0], p2[0]], [p1[1], p2[1]], color="#33415c", lw=1.4, zorder=1)
    for (px, py), (qx, qy), card in ((p1, p2, c1), (p2, p1, c2)):
        t = 0.55 / max(((qx - px) ** 2 + (qy - py) ** 2) ** 0.5, 0.01)
        ax.text(px + (qx - px) * t, py + (qy - py) * t + 0.15, card, fontsize=11,
                fontweight="bold", color="#b5179e", ha="center", zorder=4)
    if label:
        mx, my = (p1[0] + p2[0]) / 2, (p1[1] + p2[1]) / 2
        ax.text(mx, my, label, fontsize=8.5, style="italic", ha="center", va="center",
                bbox=dict(boxstyle="round,pad=0.2", fc="white", ec="#33415c", lw=0.6), zorder=3)

# self relationship on CATEGORIES (unary: parent category)
x, y, w, h = box("CATEGORIES")
ax.plot([x + w, x + w + 0.6, x + w + 0.6, x + w], [y + h - 0.6, y + h - 0.6, y + 0.4, y + 0.4],
        color="#33415c", lw=1.4, zorder=1)
ax.text(x + w + 0.75, y + h / 2, "parent of\n1 : M", fontsize=8.5, style="italic", va="center")

# entity boxes
for name, (x, top, attrs) in entities.items():
    bx, by, bw, bh = box(name)
    ax.add_patch(FancyBboxPatch((bx, by), bw, bh, boxstyle="round,pad=0.02,rounding_size=0.12",
                                fc="#f8fbe6", ec="#1b263b", lw=1.6, zorder=2))
    ax.add_patch(FancyBboxPatch((bx, top - ROW * 1.2), bw, ROW * 1.2, boxstyle="square,pad=0",
                                fc="#cddc29", ec="#1b263b", lw=1.6, zorder=2))
    ax.text(bx + bw / 2, top - ROW * 0.6, name, ha="center", va="center", fontsize=10.5,
            fontweight="bold", zorder=3)
    for i, a in enumerate(attrs):
        key, _, col = a.partition(" ") if a.split(" ")[0] in ("PK", "FK", "UQ", "PK,FK", "FK,UQ") else ("", "", a)
        yy = top - ROW * (1.75 + i)
        ax.text(bx + 0.12, yy, key, fontsize=8, color="#b5179e", fontweight="bold", va="center", zorder=3)
        ax.text(bx + 0.95, yy, col, fontsize=9, va="center", zorder=3,
                fontweight="bold" if "PK" in key else "normal")

ax.text(0, 3.0, "Event Management & Ticketing System - Entity Relationship Diagram   "
        "(PK = primary key, FK = foreign key, UQ = unique, 1 / M = cardinality)",
        fontsize=11, color="#1b263b")
fig.tight_layout()
OUT.mkdir(exist_ok=True)
fig.savefig(OUT / "ERD.png", dpi=130)
fig.savefig(OUT / "ERD.svg")
print("saved", OUT / "ERD.png")
