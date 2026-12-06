-- Март–апрель 2025; январь и февраль нужны для оконных вычислений.
WITH expanded AS (
    SELECT s.store_id,date_trunc('month',s.sale_datetime) AS month,pm.brand_id,si.variant_id,
           si.quantity,si.quantity*si.price AS revenue
    FROM sale s JOIN sale_item si USING(sale_id)
    JOIN product_variant pv USING(variant_id) JOIN product_model pm USING(model_id)
    WHERE s.status <> 'cancelled'
      AND date_trunc('month',s.sale_datetime) BETWEEN timestamp '2025-01-01' AND timestamp '2025-04-01'
), repeated_metrics AS (
    SELECT store_id,month,brand_id,variant_id,
           sum(quantity) OVER w AS units,sum(revenue) OVER w AS revenue
    FROM expanded WINDOW w AS (PARTITION BY store_id,month,brand_id,variant_id)
), variant_month AS (
    SELECT DISTINCT store_id,month,brand_id,variant_id,units,revenue FROM repeated_metrics
), brand_month AS (
    SELECT store_id, month, brand_id, sum(units) AS units, sum(revenue) AS revenue,
           count(*) AS unique_variants,
           (array_agg(variant_id ORDER BY units DESC, variant_id))[1] AS top_variant_id
    FROM variant_month GROUP BY store_id, month, brand_id
), calendar AS (
    SELECT st.store_id, m.month, b.brand_id, b.name AS brand_name,
           coalesce(x.units,0) AS units, coalesce(x.revenue,0) AS revenue,
           coalesce(x.unique_variants,0) AS unique_variants, x.top_variant_id
    FROM store st CROSS JOIN brand b
    CROSS JOIN generate_series(timestamp '2025-01-01',timestamp '2025-04-01',interval '1 month') m(month)
    LEFT JOIN brand_month x ON (x.store_id,x.month,x.brand_id)=(st.store_id,m.month,b.brand_id)
), metrics AS (
    SELECT *, revenue/nullif(units,0) AS avg_unit_price,
           100*revenue/nullif(sum(revenue) OVER (PARTITION BY store_id,month),0) AS revenue_share_pct,
           lag(revenue) OVER w AS previous_revenue,
           avg(revenue) OVER (w ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS avg_revenue_3m,
           dense_rank() OVER (PARTITION BY store_id,month ORDER BY revenue DESC) AS monthly_rank
    FROM calendar WINDOW w AS (PARTITION BY store_id,brand_id ORDER BY month)
), report AS (
    SELECT *, sum(revenue) OVER (PARTITION BY store_id,brand_id) AS period_revenue
    FROM metrics WHERE month >= timestamp '2025-03-01'
)
SELECT store_id, month, brand_id, brand_name, units, revenue, round(avg_unit_price,2) AS avg_unit_price,
       unique_variants, top_variant_id, round(revenue_share_pct,2) AS revenue_share_pct,
       revenue-previous_revenue AS revenue_change,
       round(100*(revenue-previous_revenue)/nullif(previous_revenue,0),2) AS revenue_change_pct,
       round(avg_revenue_3m,2) AS avg_revenue_3m, monthly_rank, period_revenue,
       dense_rank() OVER (PARTITION BY store_id ORDER BY period_revenue DESC) AS period_rank
FROM report ORDER BY store_id,month,monthly_rank,brand_id;
