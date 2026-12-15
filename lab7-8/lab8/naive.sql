-- psql. Обе сессии должны остановиться на prompt; затем продолжить T1, потом T2.
\set ON_ERROR_STOP on
SET search_path TO lab_cosmetics;
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT bonus_balance>=80 AS enough,bonus_balance-80 AS new_balance FROM customer WHERE customer_id=1 \gset
\echo enough=:enough new_balance=:new_balance
\prompt 'Enter по сценарию: ' step
\if :enough
UPDATE customer SET bonus_balance=:new_balance WHERE customer_id=1;
INSERT INTO bonus_operation(customer_id,op_type,bonus_amount,balance_after) VALUES(1,'redemption',80,:new_balance);
\endif
COMMIT;
