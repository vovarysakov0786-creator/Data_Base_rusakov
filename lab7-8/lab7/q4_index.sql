CREATE INDEX lab7_rec_customer_latest ON recommendation (customer_id, created_at DESC, recommendation_id DESC);
CREATE INDEX lab7_rec_created ON recommendation (created_at) INCLUDE (recommendation_id,customer_id,consultant_id);
CREATE INDEX lab7_sale_customer_ts ON sale (customer_id,sale_datetime) INCLUDE (sale_id) WHERE status <> 'cancelled';
ANALYZE;
