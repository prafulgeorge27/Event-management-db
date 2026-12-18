# Event Management & Ticketing System – Relational Database (MySQL)

A relational database for a company that runs events such as conferences,
concerts and workshops. It covers venues, organizers, categories, events,
agendas (sessions and speakers), ticket types, participants, bookings,
tickets, payments and check-ins at the door.

* **ER diagram:** [docs/ERD.png](docs/ERD.png)
* **Normalization walk-through:** [docs/normalization.md](docs/normalization.md)
* **Video demonstration:** _add your link here_

## What's in each file

| Topic | File |
|---|---|
| 14 tables in 3NF/BCNF with PK, FK, UNIQUE, NOT NULL, CHECK, ENUM and DEFAULT constraints, and an ON DELETE rule picked for each relationship | `sql/01_schema.sql` |
| 8 business rules as triggers (quota, capacity, totals, audit log, …) | `sql/02_triggers.sql` |
| Made-up sample data (65 bookings, 204 tickets, 70 payments, 101 check-ins) | `sql/03_sample_data.sql` |
| CRUD operations | `sql/04_crud_operations.sql` |
| INNER, LEFT, RIGHT, FULL (emulated) and SELF joins, GROUP BY, HAVING | `sql/05_joins_and_aggregations.sql` |
| Subqueries, a recursive CTE, window functions, CASE, views | `sql/06_advanced_queries_and_views.sql` |
| Stored functions and procedures, transactions, ROLLBACK, SAVEPOINT, row locking | `sql/07_procedures_functions_transactions.sql` |
| Indexes, checked with EXPLAIN / EXPLAIN ANALYZE on 100k rows | `sql/08_indexing_performance.sql` |
| 22 automated integrity tests (all PASS) | `sql/09_tests.sql` |

## How to run

You need **MySQL 8.0 or newer**, because the scripts use CTEs and window
functions.

**MySQL Workbench or DBeaver:** open and run `sql/01_…` to `sql/09_…` in order.

**Command line** (from this folder):

```powershell
mysql -u root -p
```

then, at the MySQL prompt:

```sql
SOURCE sql/run_all.sql;
```

You can run everything again as often as you like, since `01_schema.sql`
drops and recreates the `event_management` database.

## Repository structure

```
event-management-db/
├── README.md
├── sql/                     SQL scripts, run in numeric order
├── scripts/
│   ├── generate_sample_data.py   creates sql/03_sample_data.sql (fixed seed)
│   └── draw_erd.py               creates docs/ERD.png / ERD.svg
└── docs/
    ├── ERD.png, ERD.svg     ER diagram
    └── normalization.md     1NF → BCNF walk-through
```

## Data

All the data is made up. `scripts/generate_sample_data.py` creates it with
a fixed random seed, so running the script again gives the same rows. I
didn't use any external dataset or the module's e-commerce exercise data.
Names, e-mail addresses (`*.example` domains) and venues are fictional.
