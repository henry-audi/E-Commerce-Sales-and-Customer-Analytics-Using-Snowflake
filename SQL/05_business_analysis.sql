-- Compare customer review scores and review coverage for late and on-time deliveries.
SELECT
    CASE WHEN is_late THEN 'Late' ELSE 'On time' END AS delivery_group,
    COUNT(*) AS eligible_orders,
    COUNT(avg_review_score) AS reviewed_orders,
    ROUND(
        100.0 * COUNT(avg_review_score) / NULLIF(COUNT(*), 0), 2
    ) AS review_coverage_pct,
    ROUND(AVG(avg_review_score), 2) AS avg_review_score
FROM OLIST_ANALYTICS.MART.FACT_ORDERS
WHERE is_late IS NOT NULL
GROUP BY is_late
ORDER BY is_late;

-- Analyze how customer review scores vary with the length of delivery delays.
WITH delivery_bands AS (
    SELECT
        CASE
            WHEN NOT is_late THEN 0
            WHEN DATEDIFF(day, estimated_delivery_date, delivery_date) <= 3 THEN 1
            WHEN DATEDIFF(day, estimated_delivery_date, delivery_date) <= 7 THEN 2
            ELSE 3
        END AS band_id,
        avg_review_score
    FROM OLIST_ANALYTICS.MART.FACT_ORDERS
    WHERE is_late IS NOT NULL
)
SELECT
    CASE band_id
        WHEN 0 THEN 'On time'
        WHEN 1 THEN '1–3 days late'
        WHEN 2 THEN '4–7 days late'
        ELSE '8+ days late'
    END AS delivery_group,
    COUNT(*) AS eligible_orders,
    COUNT(avg_review_score) AS reviewed_orders,
    ROUND(AVG(avg_review_score), 2) AS avg_review_score
FROM delivery_bands
GROUP BY band_id
ORDER BY band_id;

-- Calculate monthly merchandise sales, delivered orders, and average order value.
SELECT
    DATE_TRUNC('month', purchase_date) AS purchase_month,
    COUNT(*) AS delivered_orders,
    COUNT(*) - COUNT(item_value_brl) AS orders_missing_item_value,
    SUM(item_value_brl) AS merchandise_sales_brl,
    ROUND(AVG(item_value_brl), 2) AS avg_order_value_brl
FROM OLIST_ANALYTICS.MART.FACT_ORDERS
WHERE order_status = 'delivered'
GROUP BY DATE_TRUNC('month', purchase_date)
ORDER BY purchase_month;

-- Calculate month-over-month sales growth by comparing consecutive calendar months.
WITH monthly_sales AS (
    SELECT
        DATE_TRUNC('month', purchase_date) AS purchase_month,
        COUNT(*) AS delivered_orders,
        SUM(item_value_brl) AS merchandise_sales_brl
    FROM OLIST_ANALYTICS.MART.FACT_ORDERS
    WHERE order_status = 'delivered'
    GROUP BY DATE_TRUNC('month', purchase_date)
)
SELECT
    current_month.purchase_month,
    current_month.delivered_orders,
    current_month.merchandise_sales_brl,
    prior_month.merchandise_sales_brl AS prior_month_sales_brl,
    ROUND(
        100.0 * (
            current_month.merchandise_sales_brl - prior_month.merchandise_sales_brl
        ) / NULLIF(prior_month.merchandise_sales_brl, 0),
        2
    ) AS sales_growth_pct,
    SUM(current_month.delivered_orders) OVER () AS total_delivered_orders
FROM monthly_sales AS current_month
LEFT JOIN monthly_sales AS prior_month
    ON prior_month.purchase_month = DATEADD(month, -1, current_month.purchase_month)
ORDER BY current_month.purchase_month;

-- Rank product categories by merchandise sales and calculate their share of total sales.
WITH category_sales AS (
    SELECT
        COALESCE(
            p.product_category_name_english,
            p.product_category_name,
            'Uncategorized'
        ) AS product_category,
        COUNT(*) AS item_lines,
        COUNT(DISTINCT i.order_id) AS delivered_orders,
        SUM(i.item_price) AS merchandise_sales_brl
    FROM OLIST_ANALYTICS.STAGING.ORDER_ITEMS AS i
    JOIN OLIST_ANALYTICS.MART.FACT_ORDERS AS o
        ON i.order_id = o.order_id
    LEFT JOIN OLIST_ANALYTICS.STAGING.PRODUCTS AS p
        ON i.product_id = p.product_id
    WHERE o.order_status = 'delivered'
    GROUP BY 1
)
SELECT
    product_category,
    item_lines,
    delivered_orders,
    merchandise_sales_brl,
    ROUND(
        100.0 * merchandise_sales_brl
        / NULLIF(SUM(merchandise_sales_brl) OVER (), 0),
        2
    ) AS sales_share_pct,
    SUM(merchandise_sales_brl) OVER () AS total_merchandise_sales_brl
FROM category_sales
ORDER BY merchandise_sales_brl DESC, product_category;

-- Identify one-time and repeat shoppers and calculate the repeat purchase rate.
WITH orders_per_shopper AS (
    SELECT
        c.customer_unique_id,
        COUNT(*) AS delivered_orders
    FROM OLIST_ANALYTICS.MART.FACT_ORDERS AS o
    JOIN OLIST_ANALYTICS.STAGING.CUSTOMERS AS c
        ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND c.customer_unique_id IS NOT NULL
    GROUP BY c.customer_unique_id
)
SELECT
    COUNT(*) AS shoppers_with_delivered_orders,
    COUNT(CASE WHEN delivered_orders = 1 THEN 1 END) AS one_time_shoppers,
    COUNT(CASE WHEN delivered_orders >= 2 THEN 1 END) AS repeat_shoppers,
    ROUND(
        100.0 * COUNT(CASE WHEN delivered_orders >= 2 THEN 1 END)
        / NULLIF(COUNT(*), 0), 2
    ) AS repeat_purchase_pct,
    SUM(delivered_orders) AS delivered_orders_with_shopper_id
FROM orders_per_shopper;

-- Compare spending patterns and sales contributions of one-time and repeat shoppers.
WITH shopper_sales AS (
    SELECT
        c.customer_unique_id,
        COUNT(*) AS delivered_orders,
        SUM(o.item_value_brl) AS merchandise_sales_brl
    FROM OLIST_ANALYTICS.MART.FACT_ORDERS AS o
    JOIN OLIST_ANALYTICS.STAGING.CUSTOMERS AS c
        ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND c.customer_unique_id IS NOT NULL
    GROUP BY c.customer_unique_id
),
segment_sales AS (
    SELECT
        CASE WHEN delivered_orders = 1 THEN 'One-time' ELSE 'Repeat' END
            AS shopper_segment,
        COUNT(*) AS shoppers,
        SUM(delivered_orders) AS delivered_orders,
        SUM(merchandise_sales_brl) AS merchandise_sales_brl
    FROM shopper_sales
    GROUP BY 1
)
SELECT
    shopper_segment,
    shoppers,
    delivered_orders,
    merchandise_sales_brl,
    ROUND(merchandise_sales_brl / NULLIF(shoppers, 0), 2)
        AS avg_spend_per_shopper_brl,
    ROUND(
        100.0 * merchandise_sales_brl
        / NULLIF(SUM(merchandise_sales_brl) OVER (), 0), 2
    ) AS sales_share_pct
FROM segment_sales
ORDER BY delivered_orders DESC;

-- Analyze payment method usage and each method's share of total payment value.
SELECT
    COALESCE(p.payment_type, 'unknown') AS payment_method,
    COUNT(*) AS payment_records,
    COUNT(DISTINCT p.order_id) AS delivered_orders_using_method,
    SUM(p.payment_value_brl) AS payment_value_brl,
    ROUND(
        100.0 * SUM(p.payment_value_brl)
        / NULLIF(SUM(SUM(p.payment_value_brl)) OVER (), 0),
        2
    ) AS payment_value_share_pct
FROM OLIST_ANALYTICS.STAGING.ORDER_PAYMENTS AS p
JOIN OLIST_ANALYTICS.MART.FACT_ORDERS AS o
    ON p.order_id = o.order_id
WHERE o.order_status = 'delivered'
GROUP BY 1
ORDER BY delivered_orders_using_method DESC, payment_method;

-- Evaluate sales performance, average order value, and sales contribution by customer state.
WITH state_sales AS (
    SELECT
        COALESCE(c.customer_state, 'Unknown') AS customer_state,
        COUNT(*) AS delivered_orders,
        SUM(o.item_value_brl) AS merchandise_sales_brl,
        ROUND(AVG(o.item_value_brl), 2) AS avg_order_value_brl
    FROM OLIST_ANALYTICS.MART.FACT_ORDERS AS o
    LEFT JOIN OLIST_ANALYTICS.STAGING.CUSTOMERS AS c
        ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
    GROUP BY 1
)
SELECT
    customer_state,
    delivered_orders,
    merchandise_sales_brl,
    avg_order_value_brl,
    ROUND(
        100.0 * merchandise_sales_brl
        / NULLIF(SUM(merchandise_sales_brl) OVER (), 0),
        2
    ) AS sales_share_pct,
    SUM(delivered_orders) OVER () AS total_delivered_orders,
    SUM(merchandise_sales_brl) OVER () AS total_merchandise_sales_brl
FROM state_sales
ORDER BY merchandise_sales_brl DESC, customer_state;

-- Identify the 10 sellers with the highest late delivery rates among those with at least 100 eligible orders.
WITH seller_orders AS (
    SELECT DISTINCT
        i.seller_id,
        o.order_id,
        o.is_late
    FROM OLIST_ANALYTICS.STAGING.ORDER_ITEMS AS i
    JOIN OLIST_ANALYTICS.MART.FACT_ORDERS AS o
        ON i.order_id = o.order_id
    WHERE o.is_late IS NOT NULL
      AND i.seller_id IS NOT NULL
)
SELECT
    seller_id,
    COUNT(*) AS eligible_orders,
    COUNT(CASE WHEN is_late THEN 1 END) AS late_orders,
    ROUND(
        100.0 * COUNT(CASE WHEN is_late THEN 1 END) / COUNT(*),
        2
    ) AS late_delivery_pct
FROM seller_orders
GROUP BY seller_id
HAVING COUNT(*) >= 100
ORDER BY late_delivery_pct DESC, eligible_orders DESC, seller_id
LIMIT 10;

-- Identify the 10 product categories with the lowest average order review scores.
-- Require at least 100 reviewed orders per category.
WITH reviewed_order_categories AS (
    SELECT DISTINCT
        o.order_id,
        COALESCE(
            p.product_category_name_english,
            p.product_category_name,
            'Uncategorized'
        ) AS product_category,
        o.avg_review_score
    FROM OLIST_ANALYTICS.MART.FACT_ORDERS AS o
    JOIN OLIST_ANALYTICS.STAGING.ORDER_ITEMS AS i
        ON o.order_id = i.order_id
    LEFT JOIN OLIST_ANALYTICS.STAGING.PRODUCTS AS p
        ON i.product_id = p.product_id
    WHERE o.order_status = 'delivered'
      AND o.avg_review_score IS NOT NULL
)
SELECT
    product_category,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(avg_review_score), 2) AS avg_order_review_score
FROM reviewed_order_categories
GROUP BY product_category
HAVING COUNT(*) >= 100
ORDER BY AVG(avg_review_score), reviewed_orders DESC, product_category
LIMIT 10;

-- Calculate unique shoppers and the on-time delivery rate for the executive dashboard.
SELECT
    COUNT(DISTINCT c.customer_unique_id) AS unique_shoppers,
    ROUND(
        100.0 * COUNT(CASE WHEN o.is_late = FALSE THEN 1 END)
        / NULLIF(COUNT(o.is_late), 0),
        2
    ) AS on_time_delivery_pct
FROM OLIST_ANALYTICS.MART.FACT_ORDERS AS o
LEFT JOIN OLIST_ANALYTICS.STAGING.CUSTOMERS AS c
    ON o.customer_id = c.customer_id
WHERE o.order_status = 'delivered';