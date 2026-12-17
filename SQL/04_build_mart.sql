-- Build an order-level fact view combining sales, payments, delivery performance, and reviews.
CREATE OR REPLACE VIEW OLIST_ANALYTICS.MART.FACT_ORDERS AS

-- Aggregate item quantities, merchandise values, and freight charges by order.
WITH items_by_order AS (
    SELECT
        order_id,
        COUNT(*) AS item_count,
        SUM(item_price) AS item_value_brl,
        SUM(freight_charge) AS freight_brl
    FROM OLIST_ANALYTICS.STAGING.ORDER_ITEMS
    GROUP BY order_id
),

-- Aggregate payments by order to prevent double counting during joins.
payments_by_order AS (
    SELECT
        order_id,
        SUM(payment_value_brl) AS payment_value_brl
    FROM OLIST_ANALYTICS.STAGING.ORDER_PAYMENTS
    GROUP BY order_id
)

-- Combine order details with aggregated item, payment, and review data.
SELECT
    o.order_id,
    o.customer_id,
    o.order_status,
    TO_DATE(o.purchased_at) AS purchase_date,
    TO_DATE(o.delivered_at) AS delivery_date,
    TO_DATE(o.estimated_delivery_at) AS estimated_delivery_date,

    -- Flag late deliveries when both actual and estimated delivery dates are available.
    CASE
        WHEN o.order_status = 'delivered'
         AND o.delivered_at IS NOT NULL
         AND o.estimated_delivery_at IS NOT NULL
        THEN TO_DATE(o.delivered_at) > TO_DATE(o.estimated_delivery_at)
    END AS is_late,
    COALESCE(i.item_count, 0) AS item_count,
    i.item_value_brl,
    i.freight_brl,
    p.payment_value_brl,
    r.avg_review_score
FROM OLIST_ANALYTICS.STAGING.ORDERS AS o
LEFT JOIN items_by_order AS i ON o.order_id = i.order_id
LEFT JOIN payments_by_order AS p ON o.order_id = p.order_id
LEFT JOIN OLIST_ANALYTICS.STAGING.REVIEWS_BY_ORDER AS r
    ON o.order_id = r.order_id;

-- Validate order uniqueness, financial totals, review coverage, and delivery metrics.
SELECT
    COUNT(*) AS order_rows,
    COUNT(DISTINCT order_id) AS unique_orders,
    SUM(item_count) AS item_rows,
    SUM(item_value_brl) AS item_value_brl,
    SUM(freight_brl) AS freight_brl,
    SUM(payment_value_brl) AS payments_brl,
    COUNT(avg_review_score) AS reviewed_orders,
    COUNT(is_late) AS eligible_deliveries,
    COUNT(CASE WHEN is_late THEN 1 END) AS late_deliveries
FROM OLIST_ANALYTICS.MART.FACT_ORDERS;