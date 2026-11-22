-- FEFO: раньше истекающий годный товар реализуется первым.
WITH params AS (
 SELECT DATE '2025-01-01' AS date_from,
        DATE '2025-07-01' AS date_to,
        TIMESTAMP '2025-07-01 00:00:00' AS as_of,
        30 AS expiry_horizon_days
),
sale_line AS (
 SELECT s.sale_id, s.customer_id, s.store_id, s.sale_datetime, si.sale_item_id,
        si.stock_id, si.variant_id, si.quantity, si.price::numeric AS price,
        si.quantity*si.price::numeric AS revenue
 FROM public.sale s JOIN public.sale_item si USING (sale_id)
 WHERE s.status='completed' AND si.status IS DISTINCT FROM 'cancelled'
),
-- batch_stock — снимок, а не журнал. last_modified помогает обнаружить более поздний снимок.
stock AS (
 SELECT bs.stock_id, bs.store_id,b.batch_id,b.variant_id,b.batch_number,
        b.expiration_date,b.status,bs.last_modified,
        greatest(bs.quantity-COALESCE(bs.reserved_quantity,0),0)::numeric AS available,
        b.status='active' AND b.expiration_date>=p.as_of::date AS can_sell
 FROM public.batch_stock bs JOIN public.batch b USING (batch_id)
 JOIN public.supply sp USING (supply_id) CROSS JOIN params p
 WHERE sp.supply_date<=p.as_of::date
),
sales30 AS (
 SELECT l.store_id,l.variant_id,sum(l.quantity)/30.0 AS daily_units
 FROM sale_line l CROSS JOIN params p
 WHERE l.sale_datetime>=p.as_of-interval '30 days' AND l.sale_datetime<p.as_of
 GROUP BY l.store_id,l.variant_id
),
missing_cert_categories AS (
 SELECT v.variant_id,mc.category_id
 FROM public.product_variant v JOIN public.model_category mc ON mc.model_id=v.model_id
 WHERE EXISTS(SELECT 1 FROM public.category_certification cc
              WHERE cc.category_id=mc.category_id AND cc.is_mandatory)
 AND NOT EXISTS(
 SELECT 1 FROM public.category_certification cc
 JOIN public.variant_certification vc ON vc.certificate_id=cc.certificate_id
 JOIN public.certificate c ON c.certificate_id=vc.certificate_id CROSS JOIN params p
 WHERE cc.category_id=mc.category_id AND cc.is_mandatory
 AND vc.variant_id=v.variant_id AND vc.inclusion_date<=p.as_of::date
 AND c.status='valid' AND c.issue_date<=p.as_of::date AND c.expiry_date>=p.as_of::date
 )
),
cert AS (
 SELECT variant_id,array_agg(category_id ORDER BY category_id) AS missing_categories
 FROM missing_cert_categories GROUP BY variant_id
),
-- Кандидат на проверку FEFO: существовала более ранняя по сроку годности партия.
-- Наличие свободного остатка этой партии в момент продажи неизвестно.
fefo_totals AS (
 SELECT l.store_id,l.variant_id,count(*) AS fefo_unknown_lines,
        count(*) FILTER (WHERE older.has_candidate) AS fefo_candidate_lines,
        array_agg(l.sale_item_id ORDER BY l.sale_item_id)
          FILTER (WHERE older.has_candidate) AS candidate_sale_item_ids
 FROM sale_line l JOIN public.batch_stock used ON used.stock_id=l.stock_id
 JOIN public.batch ub ON ub.batch_id=used.batch_id CROSS JOIN params p
 CROSS JOIN LATERAL (SELECT EXISTS (
   SELECT 1 FROM public.batch_stock os JOIN public.batch ob USING (batch_id)
   JOIN public.supply sp USING (supply_id)
   WHERE os.store_id=l.store_id AND ob.variant_id=l.variant_id
     AND sp.supply_date<=l.sale_datetime::date
     AND ob.expiration_date>=l.sale_datetime::date AND ob.expiration_date<ub.expiration_date
 ) AS has_candidate) older
 WHERE l.sale_datetime>=p.date_from AND l.sale_datetime<p.date_to
 GROUP BY l.store_id,l.variant_id
),
queue AS (
 SELECT s.*,COALESCE(a.daily_units,0) AS daily_units,
 sum(CASE WHEN s.can_sell THEN s.available ELSE 0 END) OVER(
 PARTITION BY s.store_id,s.variant_id ORDER BY s.expiration_date,s.batch_id
 ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_sellable,
 greatest(s.expiration_date-p.as_of::date+1,0) AS days_until_expiry
 FROM stock s CROSS JOIN params p LEFT JOIN sales30 a
 ON a.store_id=s.store_id AND a.variant_id=s.variant_id
),
shortages AS (
 SELECT *,max(greatest(cumulative_sellable-floor(daily_units*days_until_expiry),0))
 OVER(PARTITION BY store_id,variant_id ORDER BY expiration_date,batch_id
 ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_shortage
 FROM queue
),
risks AS (
 SELECT *,CASE WHEN can_sell THEN cumulative_shortage-COALESCE(lag(cumulative_shortage)
 OVER(PARTITION BY store_id,variant_id ORDER BY expiration_date,batch_id),0)
 ELSE available END AS at_risk_units
 FROM shortages
),
result AS (
 SELECT r.*,sum(available) OVER(PARTITION BY store_id,variant_id) AS variant_available,
 sum(CASE WHEN can_sell THEN available ELSE 0 END) OVER(PARTITION BY store_id,variant_id) AS variant_sellable,
 sum(at_risk_units) OVER(PARTITION BY store_id,variant_id) AS variant_at_risk,
 count(*) FILTER(WHERE available>0 AND expiration_date>=p.as_of::date
 AND expiration_date<p.as_of::date+p.expiry_horizon_days)
 OVER(PARTITION BY store_id,variant_id) AS expiring_batch_count
 FROM risks r CROSS JOIN params p
)
SELECT r.store_id,s.address,r.variant_id,v.variant_sku,r.batch_id,r.batch_number,
 r.expiration_date,r.status,r.available AS batch_available,r.variant_available,
 r.expiring_batch_count,round(r.daily_units,4) AS average_daily_units_30d,
 ceil(r.variant_sellable/NULLIF(r.daily_units,0)) AS projected_days_to_sell,
 r.days_until_expiry,r.at_risk_units,r.variant_at_risk,r.can_sell,
 r.last_modified, (r.last_modified>=p.as_of) AS snapshot_updated_after_cutoff,
 NULL::bigint AS fefo_violating_lines,
 COALESCE(f.fefo_unknown_lines,0) AS fefo_unknown_lines,
 COALESCE(f.fefo_candidate_lines,0) AS fefo_candidate_lines, f.candidate_sale_item_ids,
 c.variant_id IS NOT NULL AS missing_mandatory_certificate,c.missing_categories
FROM result r CROSS JOIN params p JOIN public.store s ON s.store_id=r.store_id
JOIN public.product_variant v ON v.variant_id=r.variant_id
LEFT JOIN fefo_totals f ON f.store_id=r.store_id AND f.variant_id=r.variant_id
LEFT JOIN cert c ON c.variant_id=r.variant_id
ORDER BY r.variant_at_risk DESC,r.at_risk_units DESC,r.store_id,r.variant_id,r.expiration_date,r.batch_id;
