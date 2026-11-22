WITH
params AS (
    SELECT DATE '2025-01-01' AS date_from,
           DATE '2025-07-01' AS date_to
),
-- Полный список календарных месяцев, включая два месяца до начала отчёта.
months AS (
    SELECT generate_series(
        p.date_from - INTERVAL '2 months',
        p.date_to - INTERVAL '1 month',
        INTERVAL '1 month'
    )::date AS month
    FROM params p
),
-- Соединяем чеки, их строки, варианты, модели и бренды.
sale_lines AS (
    SELECT s.store_id,
           s.sale_datetime,
           si.sale_item_id,
           si.variant_id,
           si.quantity,
           si.price,
           si.quantity * si.price::numeric AS revenue,
           pm.brand_id
    FROM public.sale s
    JOIN public.sale_item si ON si.sale_id = s.sale_id
    JOIN public.product_variant pv ON pv.variant_id = si.variant_id
    JOIN public.product_model pm ON pm.model_id = pv.model_id
    CROSS JOIN params p
    WHERE s.status = 'completed'
      AND si.status IS DISTINCT FROM 'cancelled'
      AND s.sale_datetime >= p.date_from - INTERVAL '2 months'
      AND s.sale_datetime < p.date_to
),
-- Пары магазин–бренд, для которых были продажи в расширенном периоде.
store_brand_pairs AS (
    SELECT DISTINCT store_id, brand_id
    FROM sale_lines
),
-- Продажи по магазину, бренду и календарному месяцу.
monthly_sales AS (
    SELECT store_id,
           brand_id,
           date_trunc('month', sale_datetime)::date AS month,
           SUM(quantity) AS units_sold,
           SUM(revenue) AS revenue,
           COUNT(DISTINCT variant_id) AS unique_variants_sold
    FROM sale_lines
    GROUP BY store_id, brand_id, date_trunc('month', sale_datetime)::date
),
-- Продажи каждого варианта за выбранный период, без дополнительных месяцев.
variant_totals AS (
    SELECT l.store_id,
           l.brand_id,
           l.variant_id,
           SUM(l.quantity) AS variant_units,
           SUM(l.revenue) AS variant_revenue
    FROM sale_lines l
    CROSS JOIN params p
    WHERE l.sale_datetime >= p.date_from
      AND l.sale_datetime < p.date_to
    GROUP BY l.store_id, l.brand_id, l.variant_id
    HAVING SUM(l.quantity) > 0
),
-- Лидер по количеству; при равенстве — по выручке, затем по ID варианта.
variant_ranks AS (
    SELECT vt.*,
           ROW_NUMBER() OVER (
               PARTITION BY store_id, brand_id
               ORDER BY variant_units DESC, variant_revenue DESC, variant_id
           ) AS variant_rank
    FROM variant_totals vt
),
-- Календарь заполняет отсутствующие месяцы нулевыми продажами.
calendar AS (
    SELECT sb.store_id,
           sb.brand_id,
           m.month,
           COALESCE(ms.units_sold, 0) AS units_sold,
           COALESCE(ms.revenue, 0) AS revenue,
           COALESCE(ms.unique_variants_sold, 0) AS unique_variants_sold
    FROM store_brand_pairs sb
    CROSS JOIN months m
    LEFT JOIN monthly_sales ms
        ON ms.store_id = sb.store_id
       AND ms.brand_id = sb.brand_id
       AND ms.month = m.month
),
-- Предыдущий календарный месяц, трёхмесячное среднее и месячная выручка магазина.
monthly_metrics AS (
    SELECT c.*,
           LAG(revenue) OVER (
               PARTITION BY store_id, brand_id ORDER BY month
           ) AS previous_month_revenue,
           AVG(revenue) OVER (
               PARTITION BY store_id, brand_id ORDER BY month
               ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
           ) AS avg_revenue_3_months,
           SUM(revenue) OVER (
               PARTITION BY store_id, month
           ) AS store_month_revenue
    FROM calendar c
),
-- Для рейтинга используем только месяцы отчётного периода.
period_totals AS (
    SELECT c.store_id, c.brand_id, SUM(c.revenue) AS period_revenue
    FROM calendar c
    CROSS JOIN params p
    WHERE c.month >= p.date_from AND c.month < p.date_to
    GROUP BY c.store_id, c.brand_id
),
brand_ranks AS (
    SELECT pt.*,
           DENSE_RANK() OVER (
               PARTITION BY store_id ORDER BY period_revenue DESC
           ) AS brand_revenue_rank
    FROM period_totals pt
)
SELECT mm.store_id,
       st.address AS store_address,
       mm.month,
       mm.brand_id,
       b.name AS brand_name,
       mm.units_sold,
       mm.revenue,
       ROUND(mm.revenue / NULLIF(mm.units_sold, 0), 2) AS average_unit_price,
       mm.unique_variants_sold,
       ROUND(100 * mm.revenue / NULLIF(mm.store_month_revenue, 0), 2)
           AS brand_share_pct,
       mm.previous_month_revenue,
       mm.revenue - mm.previous_month_revenue AS revenue_change,
       ROUND(100 * (mm.revenue - mm.previous_month_revenue)
             / NULLIF(mm.previous_month_revenue, 0), 2) AS revenue_change_pct,
       ROUND(mm.avg_revenue_3_months, 2) AS avg_revenue_3_months,
       vr.variant_id AS top_variant_id,
       pv.variant_sku AS top_variant_sku,
       vr.variant_units AS top_variant_period_units,
       br.period_revenue,
       br.brand_revenue_rank
FROM monthly_metrics mm
CROSS JOIN params p
JOIN public.store st ON st.store_id = mm.store_id
JOIN public.brand b ON b.brand_id = mm.brand_id
JOIN brand_ranks br ON br.store_id = mm.store_id AND br.brand_id = mm.brand_id
LEFT JOIN variant_ranks vr
    ON vr.store_id = mm.store_id
   AND vr.brand_id = mm.brand_id
   AND vr.variant_rank = 1
LEFT JOIN public.product_variant pv ON pv.variant_id = vr.variant_id
WHERE mm.month >= p.date_from AND mm.month < p.date_to
ORDER BY mm.store_id, br.brand_revenue_rank, mm.month, mm.brand_id;
