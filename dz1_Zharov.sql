SET search_path TO dz1;

-- Задача 1
WITH first_purchases AS (
    SELECT customer_id,
           date_trunc('month', min(created_at)) AS cohort_month
    FROM orders
    WHERE status <> 'cancelled'
    GROUP BY customer_id
),
cohort_sizes AS (
    SELECT cohort_month, count(*) AS cohort_clients
    FROM first_purchases
    GROUP BY cohort_month
),
purchase_months AS (
    SELECT DISTINCT f.customer_id,
           f.cohort_month,
           date_trunc('month', o.created_at) AS buy_month
    FROM first_purchases f
    JOIN orders o ON o.customer_id = f.customer_id
    WHERE o.status <> 'cancelled'
),
months_grid AS (
    SELECT cs.cohort_month, cs.cohort_clients, g.k
    FROM cohort_sizes cs
    CROSS JOIN generate_series(0, 6) AS g(k)
),
data_end AS (
    SELECT date_trunc('month', max(created_at)) AS last_month
    FROM orders
),
retention AS (
    SELECT gr.cohort_month,
           gr.cohort_clients,
           gr.k,
           count(pm.customer_id) AS active_clients,
           (gr.cohort_month + gr.k * interval '1 month') <= de.last_month AS lived
    FROM months_grid gr
    CROSS JOIN data_end de
    LEFT JOIN purchase_months pm
           ON pm.cohort_month = gr.cohort_month
          AND pm.buy_month    = gr.cohort_month + gr.k * interval '1 month'
    GROUP BY gr.cohort_month, gr.cohort_clients, gr.k, de.last_month
),
pivoted AS (
    SELECT cohort_month,
           max(cohort_clients) AS cohort_size,
           round(max(CASE WHEN k = 0 THEN 100.0 * active_clients / cohort_clients END), 1) AS m0,
           round(max(CASE WHEN k = 1 THEN 100.0 * active_clients / cohort_clients END), 1) AS m1,
           round(max(CASE WHEN k = 2 THEN 100.0 * active_clients / cohort_clients END), 1) AS m2,
           round(max(CASE WHEN k = 3 THEN 100.0 * active_clients / cohort_clients END), 1) AS m3,
           round(max(CASE WHEN k = 4 THEN 100.0 * active_clients / cohort_clients END), 1) AS m4,
           round(max(CASE WHEN k = 5 THEN 100.0 * active_clients / cohort_clients END), 1) AS m5,
           round(max(CASE WHEN k = 6 THEN 100.0 * active_clients / cohort_clients END), 1) AS m6
    FROM retention
    GROUP BY cohort_month
)
SELECT cohort_month,
       cohort_size,
       m0, m1, m2, m3, m4, m5, m6
FROM pivoted
ORDER BY cohort_month;

-- Задача 2а
WITH steps AS (
    SELECT CASE event_type
                WHEN 'view'  THEN 1
                WHEN 'cart'  THEN 2
                WHEN 'order' THEN 3
           END AS step,
           event_type,
           count(DISTINCT customer_id) AS clients
    FROM events
    GROUP BY event_type
)
SELECT step,
       event_type,
       clients,
       round(100.0 * clients / lag(clients)           OVER (ORDER BY step), 1) AS conv_prev_pct,
       round(100.0 * clients / first_value(clients)   OVER (ORDER BY step), 1) AS conv_first_pct
FROM steps
ORDER BY step;

-- Задача 2б
WITH weekly AS (
    SELECT date_trunc('week', created_at) AS week,
           count(DISTINCT created_at::date) AS days_with_events,
           count(DISTINCT customer_id) FILTER (WHERE event_type = 'view')  AS view_clients,
           count(DISTINCT customer_id) FILTER (WHERE event_type = 'cart')  AS cart_clients,
           count(DISTINCT customer_id) FILTER (WHERE event_type = 'order') AS order_clients
    FROM events
    GROUP BY 1
)
SELECT week,
       days_with_events,
       view_clients,
       cart_clients,
       order_clients,
       round(100.0 * cart_clients  / view_clients, 1) AS view_to_cart_pct,
       round(100.0 * order_clients / cart_clients, 1) AS cart_to_order_pct,
       round(100.0 * order_clients / view_clients, 1) AS view_to_order_pct
FROM weekly
ORDER BY week;

-- Задача 3а
WITH calendar AS (
    SELECT generate_series(date '2024-01-01', date '2024-12-31', interval '1 day')::date AS day
),
daily_revenue AS (
    SELECT o.created_at::date AS day,
           sum(oi.quantity * oi.unit_price) AS revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.status <> 'cancelled'
    GROUP BY 1
)
SELECT c.day,
       coalesce(r.revenue, 0) AS revenue,
       round(avg(coalesce(r.revenue, 0)) OVER (
           ORDER BY c.day
           ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
       ), 2) AS moving_avg_7d,
       sum(coalesce(r.revenue, 0)) OVER (
           PARTITION BY date_trunc('month', c.day)
           ORDER BY c.day
       ) AS revenue_mtd
FROM calendar c
LEFT JOIN daily_revenue r ON r.day = c.day
ORDER BY c.day;

-- Задача 3б
WITH cat_month AS (
    SELECT date_trunc('month', o.created_at) AS month,
           p.category,
           sum(oi.quantity * oi.unit_price) AS revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    JOIN products p     ON p.product_id  = oi.product_id
    WHERE o.status <> 'cancelled'
    GROUP BY 1, 2
),
with_metrics AS (
    SELECT month,
           category,
           revenue,
           100.0 * revenue / sum(revenue) OVER (PARTITION BY month) AS share_pct,
           100.0 * revenue / nullif(lag(revenue) OVER (
               PARTITION BY category ORDER BY month
           ), 0) - 100 AS mom_pct,
           row_number() OVER (PARTITION BY month ORDER BY revenue DESC) AS place
    FROM cat_month
)
SELECT month,
       place,
       category,
       revenue,
       round(share_pct, 1) AS share_pct,
       round(mom_pct, 1)   AS mom_pct
FROM with_metrics
WHERE place <= 3
ORDER BY month, place;