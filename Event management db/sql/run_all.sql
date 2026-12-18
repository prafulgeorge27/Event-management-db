-- run_all.sql: builds the database and runs every script in order.
-- Start the MySQL client from the project folder:
--     mysql -u root -p
--     mysql> SOURCE sql/run_all.sql;
-- (In Workbench or DBeaver, open and run files 01 to 09 one by one instead.)
SOURCE sql/01_schema.sql;
SOURCE sql/02_triggers.sql;
SOURCE sql/03_sample_data.sql;
SOURCE sql/04_crud_operations.sql;
SOURCE sql/05_joins_and_aggregations.sql;
SOURCE sql/06_advanced_queries_and_views.sql;
SOURCE sql/07_procedures_functions_transactions.sql;
SOURCE sql/08_indexing_performance.sql;
SOURCE sql/09_tests.sql;
