SELECT sum(total_amount) FROM sale WHERE sale_datetime >= timestamp '2025-03-01' AND sale_datetime < timestamp '2025-03-02';
