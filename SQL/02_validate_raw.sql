-- Check for duplicate and missing order IDs.
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT NULLIF(TRIM(order_id), '')) AS unique_order_ids,
    COUNT(*) - COUNT(NULLIF(TRIM(order_id), '')) AS missing_order_ids
FROM OLIST_ANALYTICS.RAW.ORDERS;

-- Check for duplicate and missing customer IDs.
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT NULLIF(TRIM(customer_id), '')) AS unique_customer_ids,
    COUNT(*) - COUNT(NULLIF(TRIM(customer_id), '')) AS missing_customer_ids
FROM OLIST_ANALYTICS.RAW.CUSTOMERS;

-- Identify orders without a matching customer.
SELECT COUNT(*) AS orders_without_customer
FROM OLIST_ANALYTICS.RAW.ORDERS AS o
LEFT JOIN OLIST_ANALYTICS.RAW.CUSTOMERS AS c
    ON NULLIF(TRIM(o.customer_id), '') = NULLIF(TRIM(c.customer_id), '')
WHERE c.customer_id IS NULL;

-- Check order item keys for uniqueness, missing values, and unmatched orders.
SELECT
    COUNT(*) AS total_item_rows,
    COUNT(DISTINCT i.order_id, i.order_item_id) AS unique_order_item_keys,
    COUNT(CASE
        WHEN NULLIF(TRIM(i.order_id), '') IS NULL
          OR NULLIF(TRIM(TO_VARCHAR(i.order_item_id)), '') IS NULL
        THEN 1
    END) AS missing_item_keys,
    COUNT(CASE WHEN o.order_id IS NULL THEN 1 END) AS items_without_order
FROM OLIST_ANALYTICS.RAW.ORDER_ITEMS AS i
LEFT JOIN OLIST_ANALYTICS.RAW.ORDERS AS o
    ON i.order_id = o.order_id;

-- Check that each product has one row and a usable ID.
SELECT
    COUNT(*) AS total_product_rows,
    COUNT(DISTINCT NULLIF(TRIM(product_id), '')) AS unique_product_ids,
    COUNT(*) - COUNT(NULLIF(TRIM(product_id), '')) AS missing_product_ids
FROM OLIST_ANALYTICS.RAW.PRODUCTS;

-- Check that each order item matches a product.
SELECT COUNT(*) AS items_without_product
FROM OLIST_ANALYTICS.RAW.ORDER_ITEMS AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM OLIST_ANALYTICS.RAW.PRODUCTS AS p
    WHERE p.product_id = i.product_id
);

-- Check that seller IDs are unique and present.
SELECT
    COUNT(*) AS total_seller_rows,
    COUNT(DISTINCT NULLIF(TRIM(seller_id), '')) AS unique_seller_ids,
    COUNT(*) - COUNT(NULLIF(TRIM(seller_id), '')) AS missing_seller_ids
FROM OLIST_ANALYTICS.RAW.SELLERS;

-- Check that each order item matches a seller.
SELECT COUNT(*) AS items_without_seller
FROM OLIST_ANALYTICS.RAW.ORDER_ITEMS AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM OLIST_ANALYTICS.RAW.SELLERS AS s
    WHERE s.seller_id = i.seller_id
);

-- Check payment keys for uniqueness, missing values, and unmatched orders.
SELECT
    COUNT(*) AS total_payment_rows,
    COUNT(DISTINCT p.order_id, p.payment_sequential) AS unique_payment_keys,
    COUNT(CASE
        WHEN NULLIF(TRIM(p.order_id), '') IS NULL
          OR NULLIF(TRIM(TO_VARCHAR(p.payment_sequential)), '') IS NULL
        THEN 1
    END) AS missing_payment_keys,
    COUNT(CASE WHEN o.order_id IS NULL THEN 1 END) AS payments_without_order
FROM OLIST_ANALYTICS.RAW.ORDER_PAYMENTS AS p
LEFT JOIN OLIST_ANALYTICS.RAW.ORDERS AS o
    ON p.order_id = o.order_id;

-- Validate review IDs, order references, and review scores on a 1–5 scale.
WITH reviews AS (
    SELECT
        review_id,
        order_id,
        TRY_TO_DOUBLE(TO_VARCHAR(review_score)) AS score
    FROM OLIST_ANALYTICS.RAW.ORDER_REVIEWS
)
SELECT
    COUNT(*) AS total_review_rows,
    COUNT(DISTINCT r.review_id) AS distinct_review_ids,
    COUNT(CASE WHEN o.order_id IS NULL THEN 1 END) AS reviews_without_order,
    COUNT(CASE
        WHEN r.score IS NULL OR r.score NOT IN (1, 2, 3, 4, 5)
        THEN 1
    END) AS invalid_scores
FROM reviews AS r
LEFT JOIN OLIST_ANALYTICS.RAW.ORDERS AS o
    ON r.order_id = o.order_id;

-- Check product category uniqueness and missing English translations.
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT NULLIF(TRIM(product_category_name), '')) AS unique_category_keys,
    COUNT(CASE
        WHEN NULLIF(TRIM(product_category_name_english), '') IS NULL
        THEN 1
    END) AS missing_english_labels
FROM OLIST_ANALYTICS.STAGING.PRODUCT_CATEGORY_TRANSLATION;

-- Check for missing ZIP code prefixes and invalid geographic coordinates.
WITH geolocation AS (
    SELECT
        NULLIF(TRIM(TO_VARCHAR(geolocation_zip_code_prefix)), '') AS zip_prefix,
        TRY_TO_DOUBLE(TO_VARCHAR(geolocation_lat)) AS latitude,
        TRY_TO_DOUBLE(TO_VARCHAR(geolocation_lng)) AS longitude
    FROM OLIST_ANALYTICS.RAW.GEOLOCATION
)
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT zip_prefix) AS unique_zip_prefixes,
    COUNT(*) - COUNT(zip_prefix) AS missing_zip_prefixes,
    COUNT(CASE
        WHEN latitude IS NULL OR latitude NOT BETWEEN -90 AND 90
          OR longitude IS NULL OR longitude NOT BETWEEN -180 AND 180
        THEN 1
    END) AS invalid_coordinate_rows
FROM geolocation;