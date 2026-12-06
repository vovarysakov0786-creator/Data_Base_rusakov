-- От когорты к покупкам: победитель определяется среди ВСЕХ рекомендаций.
WITH winners AS (
    SELECT r.recommendation_id,r.created_at,s.sale_datetime,si.quantity*si.price AS revenue
    FROM recommendation r
    JOIN LATERAL (SELECT variant_id FROM recommendation_item ri WHERE ri.recommendation_id=r.recommendation_id OFFSET 0) ri ON true
    JOIN sale s ON s.customer_id=r.customer_id AND s.sale_datetime > r.created_at
               AND s.sale_datetime <= r.created_at + interval '30 days'
               AND s.status <> 'cancelled'
    JOIN sale_item si ON si.sale_id=s.sale_id AND si.variant_id=ri.variant_id
    LEFT JOIN LATERAL (
        SELECT newer.recommendation_id
        FROM recommendation newer JOIN recommendation_item ni USING(recommendation_id)
        WHERE newer.customer_id=r.customer_id AND ni.variant_id=si.variant_id
          AND newer.created_at >= r.created_at AND newer.created_at < s.sale_datetime
          AND (newer.created_at,newer.recommendation_id) > (r.created_at,r.recommendation_id)
        LIMIT 1
    ) newer ON true
    WHERE r.created_at >= timestamp '2025-02-01' AND r.created_at < timestamp '2025-04-01'
      AND newer.recommendation_id IS NULL
), attributed AS (
    SELECT recommendation_id,count(*) AS matched_items,sum(revenue) AS revenue,
           sum(extract(epoch FROM (sale_datetime-created_at))) AS total_seconds
    FROM winners GROUP BY recommendation_id
), cohort AS (
    SELECT r.consultant_id,date_trunc('month',r.created_at) AS month,
           count(*) AS issued,count(a.recommendation_id) AS successful,
           sum(a.matched_items) AS matched_items,sum(a.revenue) AS revenue,sum(a.total_seconds) AS seconds
    FROM recommendation r LEFT JOIN attributed a USING(recommendation_id)
    WHERE r.created_at >= timestamp '2025-02-01' AND r.created_at < timestamp '2025-04-01'
    GROUP BY 1,2
), rates AS (
    SELECT c.consultant_id,c.full_name,m.month,coalesce(k.issued,0) AS issued,
           coalesce(k.successful,0) AS successful,coalesce(k.revenue,0) AS revenue,
           k.seconds/nullif(k.matched_items,0)/86400 AS avg_days,
           100.0*k.successful/nullif(k.issued,0) AS success_pct
    FROM consultant c CROSS JOIN (VALUES (timestamp '2025-02-01'),(timestamp '2025-03-01')) m(month)
    LEFT JOIN cohort k ON (k.consultant_id,k.month)=(c.consultant_id,m.month)
), trend AS (
    SELECT *,success_pct-lag(success_pct) OVER (PARTITION BY consultant_id ORDER BY month) AS change_pp
    FROM rates
)
SELECT consultant_id,full_name,month,issued,successful,revenue,round(avg_days,4) AS avg_days,
       round(success_pct,2) AS success_pct,round(change_pp,2) AS change_pp,
       CASE WHEN success_pct IS NOT NULL THEN dense_rank() OVER (PARTITION BY month ORDER BY success_pct DESC NULLS LAST) END AS efficiency_rank
FROM trend WHERE month=timestamp '2025-03-01'
ORDER BY efficiency_rank NULLS LAST,consultant_id;
