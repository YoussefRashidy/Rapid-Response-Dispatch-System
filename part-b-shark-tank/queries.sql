USE fatis_db;

-- 1. Gross Margin & Unit Economics per Active Donut
SELECT
    donut_id,
    name,
    category,
    is_viral_trend,
    base_price,
    unit_cogs,
    (base_price - unit_cogs) AS gross_profit_per_unit,
    ROUND(((base_price - unit_cogs) / NULLIF(base_price, 0)) * 100, 2) AS gross_margin_pct
FROM donuts
WHERE is_active = TRUE
ORDER BY gross_margin_pct DESC, name ASC;

-- 2. Social Campaign Performance & Safe ROI (Handles ad_spend_egp = 0)
--    Content and orders are aggregated separately BEFORE joining, so views/likes
--    are not multiplied by the number of orders (and revenue is not multiplied
--    by the number of content pieces).
WITH content_stats AS (
    SELECT
        campaign_id,
        SUM(views_count) AS total_views,
        SUM(likes_count) AS total_likes
    FROM content_pieces
    GROUP BY campaign_id
),
     order_stats AS (
         SELECT
             campaign_id,
             COUNT(*)          AS attributed_orders,
             SUM(total_amount) AS attributed_revenue_egp
         FROM orders
         WHERE campaign_id IS NOT NULL
           AND status <> 'CANCELLED'
         GROUP BY campaign_id
     )
SELECT
    sc.campaign_id,
    sc.title,
    sc.promo_code,
    sc.ad_spend_egp,
    COALESCE(cs.total_views, 0)             AS total_views,
    COALESCE(cs.total_likes, 0)             AS total_likes,
    COALESCE(os.attributed_orders, 0)       AS attributed_orders,
    COALESCE(os.attributed_revenue_egp, 0.00) AS attributed_revenue_egp,
    CASE
        WHEN sc.ad_spend_egp = 0 THEN NULL
        ELSE ROUND(((COALESCE(os.attributed_revenue_egp, 0) - sc.ad_spend_egp) / sc.ad_spend_egp) * 100, 2)
        END AS roi_pct
FROM social_campaigns sc
         LEFT JOIN content_stats cs ON cs.campaign_id = sc.campaign_id
         LEFT JOIN order_stats   os ON os.campaign_id = sc.campaign_id
ORDER BY attributed_revenue_egp DESC, sc.campaign_id;

-- 3. Kitchen Production vs. Unsold Waste Rate by Channel
SELECT
    k.name AS kitchen_name,
    k.city,
    pb.channel,
    SUM(pb.quantity_produced) AS total_produced,
    SUM(pb.quantity_unsold) AS total_unsold,
    (SUM(pb.quantity_produced) - SUM(pb.quantity_unsold)) AS total_good_units,
    ROUND((SUM(pb.quantity_unsold) / NULLIF(SUM(pb.quantity_produced), 0)) * 100, 2) AS waste_rate_pct
FROM production_batches pb
         JOIN kitchens k ON k.kitchen_id = pb.kitchen_id
GROUP BY k.kitchen_id, k.name, k.city, pb.channel
ORDER BY kitchen_name, pb.channel;

-- 4. Recipe Bill of Materials & Local vs. Imported Ingredient Cost per Donut
--    (quantity is in each ingredient's own unit_of_measure, cost_per_unit is per that unit)
SELECT
    d.donut_id,
    d.name AS donut_name,
    i.sourcing_type,
    COUNT(di.ingredient_id) AS ingredient_count,
    ROUND(SUM(di.quantity * i.cost_per_unit), 2) AS recipe_component_cost_egp
FROM donuts d
         JOIN donut_ingredients di ON di.donut_id = d.donut_id
         JOIN ingredients i ON i.ingredient_id = di.ingredient_id
GROUP BY d.donut_id, d.name, i.sourcing_type
ORDER BY d.donut_id, i.sourcing_type;

-- 5. Order Fulfillment Breakdown by Order Type, Payment Status & Payment Method
SELECT
    o.order_type,
    o.status AS order_status,
    COALESCE(p.payment_status, 'UNPAID') AS payment_status,
    COALESCE(pm.name, 'N/A') AS payment_method,
    COUNT(*) AS order_count,
    SUM(o.total_amount) AS gross_order_value_egp,
    SUM(o.delivery_fee) AS total_delivery_fees_egp
FROM orders o
         LEFT JOIN payments p ON p.order_id = o.order_id
         LEFT JOIN payment_methods pm ON pm.method_id = p.method_id
GROUP BY o.order_type, o.status, p.payment_status, pm.name
ORDER BY o.order_type, order_count DESC, payment_method;

-- 6. Active TBS Partner Stores by City & Exclusivity Window
SELECT
    partner_brand,
    city,
    COUNT(*) AS active_branches,
    MIN(exclusivity_end_date) AS earliest_exclusivity_end,
    MAX(exclusivity_end_date) AS latest_exclusivity_end
FROM partner_stores
WHERE is_active = TRUE
  AND exclusivity_end_date >= CURRENT_DATE
GROUP BY partner_brand, city
ORDER BY city;

-- 7. Top-Selling Donuts & Box Theme Preferences
SELECT
    d.donut_id,
    d.name AS donut_name,
    d.category,
    oi.box_theme,
    SUM(oi.quantity) AS total_units_sold,
    SUM(oi.quantity * oi.unit_price) AS line_item_revenue_egp
FROM order_items oi
         JOIN donuts d ON d.donut_id = oi.donut_id
         JOIN orders o ON o.order_id = oi.order_id
WHERE o.status <> 'CANCELLED'
GROUP BY d.donut_id, d.name, d.category, oi.box_theme
ORDER BY total_units_sold DESC, line_item_revenue_egp DESC;

-- 8. Ingredient Stock & Supplier Lead-Time Watchlist
SELECT
    i.ingredient_id,
    i.name AS ingredient_name,
    i.sourcing_type,
    i.unit_of_measure,
    i.stock_quantity,
    i.cost_per_unit,
    ROUND(i.stock_quantity * i.cost_per_unit, 2) AS inventory_value_egp,
    s.company_name AS supplier_name,
    s.country AS supplier_country,
    s.lead_time_days
FROM ingredients i
         JOIN suppliers s ON s.supplier_id = i.supplier_id
ORDER BY i.stock_quantity ASC, s.lead_time_days DESC;

-- 9. Delivery Demand by Area (Kitchen Expansion Opportunities)
SELECT
    a.city,
    a.district_zone,
    COUNT(o.order_id) AS total_orders,
    COUNT(DISTINCT o.user_id) AS unique_customers,
    COUNT(DISTINCT a.address_id) AS delivery_addresses,
    SUM(o.total_amount) AS total_revenue_egp,
    ROUND(AVG(o.total_amount), 2) AS average_order_value_egp
FROM orders o
         JOIN addresses a ON a.address_id = o.address_id
WHERE o.status <> 'CANCELLED'
GROUP BY a.city, a.district_zone
ORDER BY total_orders DESC, total_revenue_egp DESC;

-- 10. Customer Retention & Repeat Purchase Rate
WITH customer_order_counts AS (
    SELECT
        user_id,
        COUNT(*) AS total_orders,
        MIN(created_at) AS first_order_date,
        MAX(created_at) AS last_order_date
    FROM orders
    WHERE status <> 'CANCELLED'
    GROUP BY user_id
)
SELECT
    COUNT(*) AS total_customers,
    SUM(CASE
            WHEN total_orders >= 2 THEN 1
            ELSE 0
        END) AS repeat_customers,
    SUM(CASE
            WHEN total_orders = 1 THEN 1
            ELSE 0
        END) AS one_time_customers,
    ROUND(
            SUM(CASE WHEN total_orders >= 2 THEN 1 ELSE 0 END)
                / NULLIF(COUNT(*), 0) * 100,
            2
    ) AS repeat_purchase_rate_pct,
    ROUND(AVG(total_orders), 2) AS average_orders_per_customer
FROM customer_order_counts;