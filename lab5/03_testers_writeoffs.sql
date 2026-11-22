-- Запрос 3. Состояние на конец каждого календарного месяца.
WITH params AS (
 SELECT DATE '2025-01-01' AS date_from,
        DATE '2025-07-01' AS date_to,
        TIMESTAMP '2025-07-01 00:00:00' AS as_of,
        30 AS expiry_horizon_days
),
variant_dim AS (
 SELECT pv.variant_id, pc.category_id, pc.pao_months, pc.returnable_after_opening
 FROM public.product_variant pv
 LEFT JOIN LATERAL (
   SELECT mc.category_id FROM public.model_category mc WHERE mc.model_id=pv.model_id
   ORDER BY mc.is_primary DESC NULLS LAST, mc.category_id LIMIT 1
 ) mc ON true
 LEFT JOIN public.product_category pc ON pc.category_id=mc.category_id
),
tester_dim AS (
 SELECT t.tester_id,t.store_id,d.category_id,t.opened_date,t.status,
        LEAST(t.expiration_date,b.expiration_date,
              (t.opened_date + make_interval(months => d.pao_months))::date) AS effective_expiry,
        w.ended_at
 FROM public.tester t JOIN public.batch_stock bs USING (stock_id)
 JOIN public.batch b USING (batch_id) LEFT JOIN variant_dim d USING (variant_id)
 LEFT JOIN LATERAL (
   SELECT min(wo.write_off_datetime) AS ended_at FROM public.write_off wo
   WHERE wo.tester_id=t.tester_id AND wo.write_off_datetime>=t.opened_date
 ) w ON true
),
months AS (
 SELECT generate_series(date_from-interval '1 month',date_to-interval '1 month',
 interval '1 month')::date AS month FROM params
),
pairs AS (
 SELECT DISTINCT store_id,category_id FROM tester_dim
 UNION
 SELECT DISTINCT w.store_id,d.category_id FROM public.write_off w
 JOIN public.batch_stock bs ON bs.stock_id=w.stock_id
 JOIN public.batch b ON b.batch_id=bs.batch_id
 JOIN variant_dim d ON d.variant_id=b.variant_id
),
tester_month AS (
 SELECT x.store_id,x.category_id,m.month,
 count(t.tester_id) FILTER(WHERE t.opened_date>=m.month) AS created_testers,
 count(t.tester_id) FILTER(WHERE
 NOT (t.ended_at IS NULL AND t.status IN ('written_off','empty'))
 AND (t.ended_at IS NULL OR t.ended_at>=m.month+interval '1 month')
 AND t.effective_expiry>=(m.month+interval '1 month')::date-1) AS active_testers,
 count(t.tester_id) FILTER(WHERE
 NOT (t.ended_at IS NULL AND t.status IN ('written_off','empty'))
 AND (t.ended_at IS NULL OR t.ended_at>=m.month+interval '1 month')
 AND t.effective_expiry<(m.month+interval '1 month')::date-1) AS expired_testers,
 avg(EXTRACT(epoch FROM (t.ended_at-t.opened_date::timestamp))/86400.0)
 FILTER(WHERE t.ended_at>=m.month AND t.ended_at<m.month+interval '1 month')
 AS average_completed_use_days,
 count(t.tester_id) FILTER(WHERE t.ended_at IS NULL AND
 t.status IN ('written_off','empty')) AS unknown_end_date_testers
 FROM pairs x CROSS JOIN months m LEFT JOIN tester_dim t
 ON t.store_id=x.store_id AND t.category_id IS NOT DISTINCT FROM x.category_id
 AND t.opened_date<m.month+interval '1 month'
 GROUP BY x.store_id,x.category_id,m.month
),
writeoff_month AS (
 SELECT w.store_id,COALESCE(td.category_id,d.category_id) AS category_id,
 date_trunc('month',w.write_off_datetime)::date AS month,
 sum(w.quantity) AS all_writeoff_units,
 sum(w.quantity) FILTER(WHERE w.tester_id IS NOT NULL) AS tester_writeoff_units
 FROM public.write_off w
 LEFT JOIN tester_dim td ON td.tester_id=w.tester_id
 LEFT JOIN public.batch_stock bs ON bs.stock_id=w.stock_id
 LEFT JOIN public.batch b ON b.batch_id=bs.batch_id
 LEFT JOIN variant_dim d ON d.variant_id=b.variant_id CROSS JOIN params p
 WHERE w.write_off_datetime>=p.date_from-interval '1 month'
 AND w.write_off_datetime<p.date_to
 GROUP BY w.store_id,COALESCE(td.category_id,d.category_id),
 date_trunc('month',w.write_off_datetime)::date
),
combined AS (
 SELECT t.*,COALESCE(w.all_writeoff_units,0) AS all_writeoff_units,
 COALESCE(w.tester_writeoff_units,0) AS tester_writeoff_units,
 lag(t.expired_testers) OVER(PARTITION BY t.store_id,t.category_id ORDER BY t.month)
 AS previous_expired_testers
 FROM tester_month t LEFT JOIN writeoff_month w
 ON w.store_id=t.store_id AND w.category_id IS NOT DISTINCT FROM t.category_id
 AND w.month=t.month
),
store_rates AS (
 SELECT store_id,month,
 100.0*sum(expired_testers)/NULLIF(sum(active_testers+expired_testers),0)
 AS store_expired_share_pct
 FROM tester_month GROUP BY store_id,month
),
ranks AS (
 SELECT *,dense_rank() OVER(PARTITION BY month
 ORDER BY store_expired_share_pct DESC NULLS LAST) AS store_risk_rank FROM store_rates
)
SELECT c.store_id,s.address,c.category_id,COALESCE(pc.name,'Без категории') AS category_name,
 c.month,c.created_testers,c.active_testers,c.expired_testers,
 c.all_writeoff_units,c.tester_writeoff_units,
 round(c.average_completed_use_days,2) AS average_completed_use_days,
 round(100.0*c.tester_writeoff_units/NULLIF(c.all_writeoff_units,0),2)
 AS tester_share_of_writeoffs_pct,
 c.previous_expired_testers,c.expired_testers-c.previous_expired_testers AS expired_change,
 round(100.0*(c.expired_testers-c.previous_expired_testers)/NULLIF(c.previous_expired_testers,0),2)
 AS expired_change_pct,
 round(r.store_expired_share_pct,2) AS store_expired_share_pct,r.store_risk_rank,
 c.unknown_end_date_testers
FROM combined c CROSS JOIN params p JOIN public.store s ON s.store_id=c.store_id
LEFT JOIN public.product_category pc ON pc.category_id=c.category_id
JOIN ranks r ON r.store_id=c.store_id AND r.month=c.month
WHERE c.month>=p.date_from
ORDER BY c.month,r.store_risk_rank,c.store_id,c.category_id;
