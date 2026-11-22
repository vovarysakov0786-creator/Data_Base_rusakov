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
months AS (
 SELECT generate_series(date_from-interval '1 month',date_to-interval '1 month',
 interval '1 month')::date AS month FROM params
),
attributed AS (
 SELECT l.sale_item_id,l.revenue,l.sale_datetime,
 chosen.recommendation_id,chosen.consultant_id,chosen.created_at
 FROM sale_line l CROSS JOIN params p
 JOIN LATERAL (
 SELECT r.recommendation_id,r.consultant_id,r.created_at
 FROM public.recommendation r
 JOIN public.recommendation_item ri ON ri.recommendation_id=r.recommendation_id
 WHERE r.customer_id=l.customer_id AND ri.variant_id=l.variant_id
 AND r.created_at<=l.sale_datetime
 AND l.sale_datetime<=r.created_at+interval '30 days'
 ORDER BY r.created_at DESC,r.recommendation_id DESC LIMIT 1
 ) chosen ON true
 WHERE l.sale_datetime>=p.date_from-interval '1 month' AND l.sale_datetime<p.as_of
),
issued AS (
 SELECT r.consultant_id,date_trunc('month',r.created_at)::date AS month,
 count(*) AS recommendations,
 count(*) FILTER(WHERE r.created_at+interval '30 days'<=p.as_of)
 AS mature_recommendations
 FROM public.recommendation r CROSS JOIN params p
 WHERE r.created_at>=p.date_from-interval '1 month' AND r.created_at<p.date_to
 GROUP BY r.consultant_id,date_trunc('month',r.created_at)::date
),
-- Один документ рекомендации успешен, если куплен хотя бы один его вариант.
converted AS (
 SELECT a.consultant_id,date_trunc('month',a.created_at)::date AS month,
 count(DISTINCT a.recommendation_id) AS successful_recommendations,
 count(DISTINCT a.recommendation_id) FILTER(
 WHERE a.created_at+interval '30 days'<=p.as_of) AS mature_successful_recommendations,
 sum(a.revenue) AS attributed_revenue,
 avg(EXTRACT(epoch FROM (a.sale_datetime-a.created_at))/3600.0) AS average_hours_to_sale
 FROM attributed a CROSS JOIN params p
 WHERE a.created_at>=p.date_from-interval '1 month' AND a.created_at<p.date_to
 GROUP BY a.consultant_id,date_trunc('month',a.created_at)::date
),
calendar AS (
 SELECT c.consultant_id,c.full_name,c.store_id,m.month,
 COALESCE(i.recommendations,0) AS recommendations,
 COALESCE(v.successful_recommendations,0) AS successful_recommendations,
 COALESCE(i.mature_recommendations,0) AS mature_recommendations,
 COALESCE(v.mature_successful_recommendations,0) AS mature_successful_recommendations,
 COALESCE(v.attributed_revenue,0) AS attributed_revenue,v.average_hours_to_sale
 FROM public.consultant c CROSS JOIN months m
 LEFT JOIN issued i ON i.consultant_id=c.consultant_id AND i.month=m.month
 LEFT JOIN converted v ON v.consultant_id=c.consultant_id AND v.month=m.month
),
rates AS (
 SELECT *,100.0*successful_recommendations/NULLIF(recommendations,0) AS success_pct,
 100.0*mature_successful_recommendations/NULLIF(mature_recommendations,0)
 AS mature_success_pct FROM calendar
),
changes AS (
 SELECT *,lag(success_pct) OVER(PARTITION BY consultant_id ORDER BY month)
 AS previous_success_pct FROM rates
),
period_rates AS (
 SELECT consultant_id,
 100.0*sum(successful_recommendations)/NULLIF(sum(recommendations),0)
 AS period_success_pct
 FROM rates CROSS JOIN params p WHERE month>=p.date_from GROUP BY consultant_id
),
ranks AS (
 SELECT *,dense_rank() OVER(ORDER BY period_success_pct DESC NULLS LAST)
 AS consultant_efficiency_rank FROM period_rates
)
SELECT c.consultant_id,c.full_name,c.store_id,c.month,c.recommendations,
 c.successful_recommendations,c.attributed_revenue,
 round(c.average_hours_to_sale,2) AS average_hours_to_sale,
 round(c.success_pct,2) AS success_pct,
 round(c.previous_success_pct,2) AS previous_success_pct,
 round(c.success_pct-c.previous_success_pct,2) AS success_change_pp,
 c.mature_recommendations,c.mature_successful_recommendations,
 round(c.mature_success_pct,2) AS mature_success_pct,
 c.recommendations-c.mature_recommendations AS incomplete_observation_count,
 round(r.period_success_pct,2) AS period_success_pct,r.consultant_efficiency_rank
FROM changes c CROSS JOIN params p JOIN ranks r ON r.consultant_id=c.consultant_id
WHERE c.month>=p.date_from
ORDER BY r.consultant_efficiency_rank,c.consultant_id,c.month;
