CREATE INDEX lab7_rec_customer_latest ON recommendation (customer_id, created_at DESC, recommendation_id DESC);
ANALYZE;
