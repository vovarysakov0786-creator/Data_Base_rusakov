SELECT sum(total_amount) FROM sale WHERE sale_datetime >= timestamp '2023-01-01' AND sale_datetime < timestamp '2027-01-01';
