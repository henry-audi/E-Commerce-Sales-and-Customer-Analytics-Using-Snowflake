-- Create a sample source table to demonstrate incremental data loading.
CREATE TABLE IF NOT EXISTS OLIST_ANALYTICS.RAW.ORDERS_INCREMENTAL_DEMO (
    order_id VARCHAR NOT NULL,
    purchase_date DATE NOT NULL
);

-- Create an append-only stream to track newly inserted orders.
CREATE STREAM IF NOT EXISTS OLIST_ANALYTICS.RAW.ORDERS_DEMO_STREAM
    ON TABLE OLIST_ANALYTICS.RAW.ORDERS_INCREMENTAL_DEMO
    APPEND_ONLY = TRUE;

-- Insert five sample orders to test change tracking.
INSERT INTO OLIST_ANALYTICS.RAW.ORDERS_INCREMENTAL_DEMO (
    order_id, purchase_date
)
SELECT order_id, purchase_date
FROM OLIST_ANALYTICS.MART.FACT_ORDERS
WHERE purchase_date IS NOT NULL
ORDER BY order_id
LIMIT 5;

-- Inspect the records captured by the stream and their change type.
SELECT order_id, purchase_date, METADATA$ACTION AS change_type
FROM OLIST_ANALYTICS.RAW.ORDERS_DEMO_STREAM
ORDER BY order_id;

-- Create the staging table to receive incremental order records.
CREATE TABLE IF NOT EXISTS OLIST_ANALYTICS.STAGING.ORDERS_INCREMENTAL_DEMO (
    order_id VARCHAR NOT NULL,
    purchase_date DATE NOT NULL
);

-- Create a triggered task that loads new orders when the stream has data.
CREATE TASK IF NOT EXISTS OLIST_ANALYTICS.STAGING.LOAD_ORDERS_DEMO
    WAREHOUSE = OLIST_WH
    WHEN SYSTEM$STREAM_HAS_DATA('OLIST_ANALYTICS.RAW.ORDERS_DEMO_STREAM')
AS
-- Insert only orders that do not already exist in the staging table.
MERGE INTO OLIST_ANALYTICS.STAGING.ORDERS_INCREMENTAL_DEMO AS target
USING (
    SELECT DISTINCT order_id, purchase_date
    FROM OLIST_ANALYTICS.RAW.ORDERS_DEMO_STREAM
) AS source
    ON target.order_id = source.order_id
WHEN NOT MATCHED THEN
    INSERT (order_id, purchase_date)
    VALUES (source.order_id, source.purchase_date);

-- Activate the task to enable automated incremental loading.
ALTER TASK OLIST_ANALYTICS.STAGING.LOAD_ORDERS_DEMO RESUME;

-- Validate staged records, order uniqueness, and pending stream changes.
SELECT
    COUNT(*) AS staged_rows,
    COUNT(DISTINCT order_id) AS unique_orders,
    (SELECT COUNT(*) FROM OLIST_ANALYTICS.RAW.ORDERS_DEMO_STREAM)
        AS pending_stream_rows
FROM OLIST_ANALYTICS.STAGING.ORDERS_INCREMENTAL_DEMO;

-- Insert five additional orders to test the next incremental load.
INSERT INTO OLIST_ANALYTICS.RAW.ORDERS_INCREMENTAL_DEMO (
    order_id, purchase_date
)
SELECT o.order_id, o.purchase_date
FROM OLIST_ANALYTICS.MART.FACT_ORDERS AS o
WHERE o.purchase_date IS NOT NULL
  AND NOT EXISTS (
      SELECT 1
      FROM OLIST_ANALYTICS.RAW.ORDERS_INCREMENTAL_DEMO AS d
      WHERE d.order_id = o.order_id
  )
ORDER BY o.order_id
LIMIT 5;

-- Suspend the task to prevent unnecessary compute usage after testing.
ALTER TASK OLIST_ANALYTICS.STAGING.LOAD_ORDERS_DEMO SUSPEND;