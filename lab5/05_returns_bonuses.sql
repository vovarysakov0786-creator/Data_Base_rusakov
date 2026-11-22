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
sale_line AS (
 SELECT s.sale_id, s.customer_id, s.store_id, s.sale_datetime, si.sale_item_id,
        si.stock_id, si.variant_id, d.category_id, si.quantity, si.price::numeric AS price,
        si.quantity*si.price::numeric AS revenue
 FROM public.sale s JOIN public.sale_item si USING (sale_id)
 LEFT JOIN variant_dim d ON d.variant_id=si.variant_id
 WHERE s.status='completed' AND si.status IS DISTINCT FROM 'cancelled'
),
return_line AS (
 SELECT r.return_id,r.sale_id,r.return_datetime,l.sale_item_id,l.store_id,d.category_id,
        ri.return_quantity,ri.is_opened,l.price,ri.return_quantity*l.price AS refund,
        CASE WHEN b.expiration_date<r.return_datetime::date THEN true
             WHEN ri.batch_status::text IN ('expired','damaged','rejected','written_off') THEN true
             WHEN ri.is_opened THEN NOT d.returnable_after_opening
             WHEN ri.is_opened IS FALSE AND b.expiration_date IS NOT NULL
                  AND ri.batch_status::text='active' THEN false END AS forbidden_resale
 FROM public.return_doc r JOIN public.return_item ri USING (return_id)
 JOIN sale_line l ON l.sale_id=r.sale_id AND l.sale_item_id=ri.sale_item_id
 LEFT JOIN variant_dim d ON d.variant_id=l.variant_id
 LEFT JOIN public.batch_stock bs ON bs.stock_id=l.stock_id
 LEFT JOIN public.batch b ON b.batch_id=bs.batch_id
 WHERE r.status='completed' AND ri.return_quantity>0
),
months AS (
 SELECT generate_series(date_from-interval '1 month',date_to-interval '1 month',
 interval '1 month')::date AS month FROM params
),
pairs AS (
 SELECT DISTINCT store_id,category_id FROM sale_line
 UNION SELECT DISTINCT store_id,category_id FROM return_line
),
sales AS (
 SELECT l.store_id,l.category_id,date_trunc('month',l.sale_datetime)::date AS month,
 sum(l.quantity) AS sold_units
 FROM sale_line l CROSS JOIN params p
 WHERE l.sale_datetime>=p.date_from-interval '1 month' AND l.sale_datetime<p.date_to
 GROUP BY l.store_id,l.category_id,date_trunc('month',l.sale_datetime)::date
),
returns AS (
 SELECT r.store_id,r.category_id,date_trunc('month',r.return_datetime)::date AS month,
 sum(r.return_quantity) AS returned_units,sum(r.refund) AS refund_amount,
 sum(r.return_quantity) FILTER(WHERE r.is_opened) AS opened_returned_units,
 sum(r.return_quantity) FILTER(WHERE r.forbidden_resale) AS forbidden_units,
 sum(r.return_quantity) FILTER(WHERE r.forbidden_resale IS NULL) AS unknown_resale_units
 FROM return_line r CROSS JOIN params p
 WHERE r.return_datetime>=p.date_from-interval '1 month' AND r.return_datetime<p.date_to
 GROUP BY r.store_id,r.category_id,date_trunc('month',r.return_datetime)::date
),
bonus_by_category AS (
 -- DISTINCT нужен, если один возврат содержит несколько строк одной категории.
 -- Мультикатегорийная операция учитывается в каждой затронутой категории;
 -- счётчик нельзя суммировать по категориям для получения итога сети.
 SELECT DISTINCT bo.bonus_op_id,r.store_id,r.category_id,
 date_trunc('month',bo.op_datetime)::date AS month
 FROM public.bonus_operation bo JOIN return_line r ON r.return_id=bo.return_id
 CROSS JOIN params p
 WHERE bo.op_type='return_cancellation' AND bo.op_datetime>=p.date_from-interval '1 month'
 AND bo.op_datetime<p.date_to
 AND EXISTS(SELECT 1 FROM public.bonus_operation original
 WHERE original.sale_id=r.sale_id AND original.customer_id=bo.customer_id
 AND original.op_type='accrual' AND original.op_datetime<=bo.op_datetime)
),
bonus_counts AS (
 SELECT store_id,category_id,month,count(*) AS accrual_correction_operations
 FROM bonus_by_category GROUP BY store_id,category_id,month
),
calendar AS (
 SELECT x.store_id,x.category_id,m.month,COALESCE(s.sold_units,0) AS sold_units,
 COALESCE(r.returned_units,0) AS returned_units,COALESCE(r.refund_amount,0) AS refund_amount,
 COALESCE(r.opened_returned_units,0) AS opened_returned_units,
 COALESCE(r.forbidden_units,0) AS forbidden_units,
 COALESCE(r.unknown_resale_units,0) AS unknown_resale_units,
 -- В public.write_off нет ссылки на строку возврата. NULL не означает 0 списаний.
 NULL::bigint AS linked_writeoff_units, NULL::numeric AS linked_writeoff_retail_value,
 COALESCE(b.accrual_correction_operations,0) AS accrual_correction_operations
 FROM pairs x CROSS JOIN months m
 LEFT JOIN sales s ON s.store_id=x.store_id AND s.category_id IS NOT DISTINCT FROM x.category_id AND s.month=m.month
 LEFT JOIN returns r ON r.store_id=x.store_id AND r.category_id IS NOT DISTINCT FROM x.category_id AND r.month=m.month
 LEFT JOIN bonus_counts b ON b.store_id=x.store_id AND b.category_id IS NOT DISTINCT FROM x.category_id AND b.month=m.month
),
rates AS (
 SELECT *,100.0*returned_units/NULLIF(sold_units,0) AS return_pct,
 100.0*forbidden_units/NULLIF(returned_units-unknown_resale_units,0) AS forbidden_share_pct FROM calendar
),
changes AS (
 SELECT *,lag(return_pct) OVER(PARTITION BY store_id,category_id ORDER BY month)
 AS previous_return_pct FROM rates
),
network_category AS (
 SELECT category_id,month,100.0*sum(returned_units)/NULLIF(sum(sold_units),0)
 AS network_category_return_pct
 FROM calendar GROUP BY category_id,month
),
network_month AS (
 SELECT month,100.0*sum(returned_units)/NULLIF(sum(sold_units),0)
 AS network_return_pct FROM calendar GROUP BY month
),
store_month AS (
 SELECT store_id,month,100.0*sum(returned_units)/NULLIF(sum(sold_units),0)
 AS store_return_pct FROM calendar GROUP BY store_id,month
),
ranked AS (
 SELECT sm.*,nm.network_return_pct,sm.store_return_pct-nm.network_return_pct
 AS store_deviation_pp,
 dense_rank() OVER(PARTITION BY sm.month
 ORDER BY sm.store_return_pct-nm.network_return_pct DESC NULLS LAST) AS store_risk_rank
 FROM store_month sm JOIN network_month nm ON nm.month=sm.month
)
SELECT c.store_id,s.address,c.category_id,COALESCE(pc.name,'Без категории') AS category_name,
 c.month,c.sold_units,c.returned_units,c.refund_amount,round(c.return_pct,2) AS return_pct,
 c.opened_returned_units,c.forbidden_units,round(c.forbidden_share_pct,2) AS forbidden_share_pct,
 c.unknown_resale_units,c.linked_writeoff_units,c.linked_writeoff_retail_value,c.accrual_correction_operations,
 round(c.previous_return_pct,2) AS previous_return_pct,
 round(c.return_pct-c.previous_return_pct,2) AS return_change_pp,
 round(nc.network_category_return_pct,2) AS network_category_return_pct,
 round(c.return_pct-nc.network_category_return_pct,2) AS category_deviation_pp,
 round(r.store_return_pct,2) AS store_return_pct,round(r.network_return_pct,2) AS network_return_pct,
 round(r.store_deviation_pp,2) AS store_deviation_pp,r.store_risk_rank
FROM changes c CROSS JOIN params p JOIN public.store s ON s.store_id=c.store_id
LEFT JOIN public.product_category pc ON pc.category_id=c.category_id
JOIN network_category nc ON nc.category_id IS NOT DISTINCT FROM c.category_id AND nc.month=c.month
JOIN ranked r ON r.store_id=c.store_id AND r.month=c.month
WHERE c.month>=p.date_from
ORDER BY c.month,r.store_risk_rank,c.store_id,c.category_id;
