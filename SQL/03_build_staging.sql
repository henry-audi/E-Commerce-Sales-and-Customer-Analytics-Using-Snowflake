-- Clean product category names and remove the imported header row.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.PRODUCT_CATEGORY_TRANSLATION AS
SELECT
    NULLIF(TRIM(C1), '') AS product_category_name,
    NULLIF(TRIM(C2), '') AS product_category_name_english
FROM OLIST_ANALYTICS.RAW.PRODUCT_CATEGORY_TRANSLATION
WHERE TRIM(C1) IS DISTINCT FROM 'product_category_name'
   OR TRIM(C2) IS DISTINCT FROM 'product_category_name_english';

-- Standardize ZIP code prefixes and calculate median coordinates for each location.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.GEOLOCATION_BY_ZIP AS
WITH coordinates AS (
    SELECT
        TRIM(TO_VARCHAR(geolocation_zip_code_prefix)) AS raw_zip_prefix,
        TRY_TO_DOUBLE(TO_VARCHAR(geolocation_lat)) AS latitude,
        TRY_TO_DOUBLE(TO_VARCHAR(geolocation_lng)) AS longitude
    FROM OLIST_ANALYTICS.RAW.GEOLOCATION
)
SELECT
    LPAD(raw_zip_prefix, 5, '0') AS zip_prefix,
    MEDIAN(latitude) AS latitude,
    MEDIAN(longitude) AS longitude,
    COUNT(*) AS source_rows
FROM coordinates
WHERE REGEXP_LIKE(raw_zip_prefix, '^[0-9]{1,5}$')
  AND latitude BETWEEN -90 AND 90
  AND longitude BETWEEN -180 AND 180
GROUP BY LPAD(raw_zip_prefix, 5, '0');

-- Verify ZIP code uniqueness and the number of source records used.
SELECT
    COUNT(*) AS lookup_rows,
    COUNT(DISTINCT zip_prefix) AS unique_zip_prefixes,
    SUM(source_rows) AS source_rows_used
FROM OLIST_ANALYTICS.STAGING.GEOLOCATION_BY_ZIP;

-- Clean customer identifiers and standardize ZIP codes, cities, and state abbreviations.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.CUSTOMERS AS
WITH cleaned AS (
    SELECT
        NULLIF(TRIM(customer_id), '') AS customer_id,
        NULLIF(TRIM(customer_unique_id), '') AS customer_unique_id,
        TRIM(TO_VARCHAR(customer_zip_code_prefix)) AS raw_zip_prefix,
        NULLIF(TRIM(customer_city), '') AS customer_city,
        NULLIF(UPPER(TRIM(customer_state)), '') AS customer_state
    FROM OLIST_ANALYTICS.RAW.CUSTOMERS
)
SELECT
    customer_id,
    customer_unique_id,
    CASE
        WHEN REGEXP_LIKE(raw_zip_prefix, '^[0-9]{1,5}$')
        THEN LPAD(raw_zip_prefix, 5, '0')
    END AS zip_prefix,
    customer_city,
    customer_state
FROM cleaned;

-- Validate customer IDs, distinct shoppers, and ZIP code coverage.
SELECT
    COUNT(*) AS customer_rows,
    COUNT(DISTINCT c.customer_id) AS unique_customer_ids,
    COUNT(DISTINCT c.customer_unique_id) AS distinct_shoppers,
    COUNT(CASE WHEN c.zip_prefix IS NULL THEN 1 END) AS unusable_zip_rows,
    COUNT(CASE
        WHEN c.zip_prefix IS NOT NULL AND g.zip_prefix IS NULL THEN 1
    END) AS zip_rows_without_location
FROM OLIST_ANALYTICS.STAGING.CUSTOMERS AS c
LEFT JOIN OLIST_ANALYTICS.STAGING.GEOLOCATION_BY_ZIP AS g
    ON c.zip_prefix = g.zip_prefix;

-- Clean seller identifiers and standardize location information.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.SELLERS AS
WITH cleaned AS (
    SELECT
        NULLIF(TRIM(seller_id), '') AS seller_id,
        TRIM(TO_VARCHAR(seller_zip_code_prefix)) AS raw_zip_prefix,
        NULLIF(TRIM(seller_city), '') AS seller_city,
        NULLIF(UPPER(TRIM(seller_state)), '') AS seller_state
    FROM OLIST_ANALYTICS.RAW.SELLERS
)
SELECT
    seller_id,
    CASE
        WHEN REGEXP_LIKE(raw_zip_prefix, '^[0-9]{1,5}$')
        THEN LPAD(raw_zip_prefix, 5, '0')
    END AS zip_prefix,
    seller_city,
    seller_state
FROM cleaned;

-- Validate seller ID uniqueness and identify unusable or unmatched ZIP codes.
SELECT
    COUNT(*) AS seller_rows,
    COUNT(DISTINCT s.seller_id) AS unique_seller_ids,
    COUNT(CASE WHEN s.zip_prefix IS NULL THEN 1 END) AS unusable_zip_rows,
    COUNT(CASE
        WHEN s.zip_prefix IS NOT NULL AND g.zip_prefix IS NULL THEN 1
    END) AS zip_rows_without_location
FROM OLIST_ANALYTICS.STAGING.SELLERS AS s
LEFT JOIN OLIST_ANALYTICS.STAGING.GEOLOCATION_BY_ZIP AS g
    ON s.zip_prefix = g.zip_prefix;

-- Clean order identifiers, standardize order statuses, and convert timestamps.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.ORDERS AS
SELECT
    NULLIF(TRIM(order_id), '') AS order_id,
    NULLIF(TRIM(customer_id), '') AS customer_id,
    NULLIF(LOWER(TRIM(order_status)), '') AS order_status,
    TRY_TO_TIMESTAMP_NTZ(TO_VARCHAR(order_purchase_timestamp)) AS purchased_at,
    TRY_TO_TIMESTAMP_NTZ(TO_VARCHAR(order_approved_at)) AS approved_at,
    TRY_TO_TIMESTAMP_NTZ(TO_VARCHAR(order_delivered_carrier_date))
        AS handed_to_carrier_at,
    TRY_TO_TIMESTAMP_NTZ(TO_VARCHAR(order_delivered_customer_date))
        AS delivered_at,
    TRY_TO_TIMESTAMP_NTZ(TO_VARCHAR(order_estimated_delivery_date))
        AS estimated_delivery_at
FROM OLIST_ANALYTICS.RAW.ORDERS;

-- Check for duplicate orders, missing timestamps, and inconsistent delivery dates.
SELECT
    COUNT(*) AS order_rows,
    COUNT(DISTINCT order_id) AS unique_order_ids,
    COUNT(*) - COUNT(purchased_at) AS missing_purchase_timestamps,
    COUNT(CASE
        WHEN order_status = 'delivered'
         AND (delivered_at IS NULL OR estimated_delivery_at IS NULL)
        THEN 1
    END) AS delivered_orders_missing_dates,
    COUNT(CASE WHEN delivered_at < purchased_at THEN 1 END)
        AS deliveries_before_purchase
FROM OLIST_ANALYTICS.STAGING.ORDERS;

-- Calculate the late delivery rate, excluding orders with missing delivery dates.
WITH delivery_metrics AS (
    SELECT
        COUNT(*) AS delivered_orders,
        COUNT(CASE
            WHEN delivered_at IS NOT NULL
             AND estimated_delivery_at IS NOT NULL
            THEN 1
        END) AS eligible_deliveries,
        COUNT(CASE
            WHEN TO_DATE(delivered_at) > TO_DATE(estimated_delivery_at)
            THEN 1
        END) AS late_deliveries
    FROM OLIST_ANALYTICS.STAGING.ORDERS
    WHERE order_status = 'delivered'
)
SELECT
    delivered_orders,
    delivered_orders - eligible_deliveries AS excluded_missing_dates,
    eligible_deliveries,
    late_deliveries,
    ROUND(100.0 * late_deliveries / NULLIF(eligible_deliveries, 0), 2)
        AS late_delivery_pct
FROM delivery_metrics;

-- Clean order item identifiers and convert prices, freight charges, and shipping dates.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.ORDER_ITEMS AS
SELECT
    NULLIF(TRIM(order_id), '') AS order_id,
    TRY_TO_NUMBER(TO_VARCHAR(order_item_id)) AS order_item_id,
    NULLIF(TRIM(product_id), '') AS product_id,
    NULLIF(TRIM(seller_id), '') AS seller_id,
    TRY_TO_TIMESTAMP_NTZ(TO_VARCHAR(shipping_limit_date)) AS shipping_limit_at,
    TRY_TO_DECIMAL(TO_VARCHAR(price), 18, 2) AS item_price,
    TRY_TO_DECIMAL(TO_VARCHAR(freight_value), 18, 2) AS freight_charge
FROM OLIST_ANALYTICS.RAW.ORDER_ITEMS;

-- Validate item keys, flag invalid charges, and calculate merchandise and freight totals.
SELECT
    COUNT(*) AS item_rows,
    COUNT(DISTINCT order_id, order_item_id) AS unique_item_keys,
    COUNT(CASE WHEN item_price IS NULL OR item_price < 0 THEN 1 END)
        AS invalid_price_rows,
    COUNT(CASE WHEN freight_charge IS NULL OR freight_charge < 0 THEN 1 END)
        AS invalid_freight_rows,
    SUM(item_price) AS total_item_value_brl,
    SUM(freight_charge) AS total_freight_brl
FROM OLIST_ANALYTICS.STAGING.ORDER_ITEMS;

-- Clean product records and match category names with their English translations.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.PRODUCTS AS
WITH products AS (
    SELECT
        NULLIF(TRIM(product_id), '') AS product_id,
        NULLIF(TRIM(product_category_name), '') AS product_category_name
    FROM OLIST_ANALYTICS.RAW.PRODUCTS
)
SELECT
    p.product_id,
    p.product_category_name,
    t.product_category_name_english
FROM products AS p
LEFT JOIN OLIST_ANALYTICS.STAGING.PRODUCT_CATEGORY_TRANSLATION AS t
    ON p.product_category_name = t.product_category_name;

-- Compare raw and staged product counts and identify missing categories or translations.
SELECT
    (SELECT COUNT(*) FROM OLIST_ANALYTICS.RAW.PRODUCTS) AS raw_product_rows,
    COUNT(*) AS staged_product_rows,
    COUNT(DISTINCT product_id) AS unique_product_ids,
    COUNT(CASE WHEN product_category_name IS NULL THEN 1 END)
        AS products_without_category,
    COUNT(CASE
        WHEN product_category_name IS NOT NULL
         AND product_category_name_english IS NULL THEN 1
    END) AS products_without_translation
FROM OLIST_ANALYTICS.STAGING.PRODUCTS;

-- Standardize payment methods and convert payment values and installments to numeric types.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.ORDER_PAYMENTS AS
SELECT
    NULLIF(TRIM(order_id), '') AS order_id,
    TRY_TO_NUMBER(TO_VARCHAR(payment_sequential)) AS payment_sequential,
    NULLIF(LOWER(TRIM(payment_type)), '') AS payment_type,
    TRY_TO_NUMBER(TO_VARCHAR(payment_installments)) AS payment_installments,
    TRY_TO_DECIMAL(TO_VARCHAR(payment_value), 18, 2) AS payment_value_brl
FROM OLIST_ANALYTICS.RAW.ORDER_PAYMENTS;

-- Reconcile payment records, check for invalid values, and calculate total payments.
SELECT
    (SELECT COUNT(*) FROM OLIST_ANALYTICS.RAW.ORDER_PAYMENTS)
        AS raw_payment_rows,
    COUNT(*) AS staged_payment_rows,
    COUNT(DISTINCT order_id, payment_sequential) AS unique_payment_keys,
    COUNT(CASE
        WHEN payment_value_brl IS NULL OR payment_value_brl < 0 THEN 1
    END) AS invalid_payment_values,
    SUM(payment_value_brl) AS total_payments_brl
FROM OLIST_ANALYTICS.STAGING.ORDER_PAYMENTS;

-- Clean review identifiers and convert customer review scores to numeric values.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.ORDER_REVIEWS AS
SELECT
    NULLIF(TRIM(review_id), '') AS review_id,
    NULLIF(TRIM(order_id), '') AS order_id,
    TRY_TO_DOUBLE(TO_VARCHAR(review_score)) AS review_score
FROM OLIST_ANALYTICS.RAW.ORDER_REVIEWS;

-- Compare review counts and identify orders with multiple reviews or invalid scores.
WITH reviews_per_order AS (
    SELECT order_id, COUNT(*) AS review_rows
    FROM OLIST_ANALYTICS.STAGING.ORDER_REVIEWS
    WHERE order_id IS NOT NULL
    GROUP BY order_id
)
SELECT
    (SELECT COUNT(*) FROM OLIST_ANALYTICS.RAW.ORDER_REVIEWS)
        AS raw_review_rows,
    COUNT(*) AS staged_review_rows,
    COUNT(DISTINCT order_id) AS reviewed_orders,
    (SELECT COUNT(*) FROM reviews_per_order WHERE review_rows > 1)
        AS orders_with_multiple_reviews,
    COUNT(CASE
        WHEN review_score IS NULL OR review_score NOT IN (1, 2, 3, 4, 5)
        THEN 1
    END) AS invalid_scores
FROM OLIST_ANALYTICS.STAGING.ORDER_REVIEWS;

-- Aggregate valid reviews by order to prevent duplicate rows in downstream joins.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.STAGING.REVIEWS_BY_ORDER AS
SELECT
    order_id,
    COUNT(*) AS review_rows,
    AVG(review_score) AS avg_review_score
FROM OLIST_ANALYTICS.STAGING.ORDER_REVIEWS
WHERE order_id IS NOT NULL
  AND review_score IN (1, 2, 3, 4, 5)
GROUP BY order_id;

-- Verify that each reviewed order appears once after aggregation.
SELECT
    COUNT(*) AS reviewed_orders,
    COUNT(DISTINCT order_id) AS unique_order_ids,
    SUM(review_rows) AS source_review_rows,
    COUNT(CASE WHEN review_rows > 1 THEN 1 END)
        AS orders_with_multiple_reviews
FROM OLIST_ANALYTICS.STAGING.REVIEWS_BY_ORDER;