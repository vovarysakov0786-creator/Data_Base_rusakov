\set ON_ERROR_STOP on
SET search_path TO lab_cosmetics;
BEGIN;
DELETE FROM bonus_operation WHERE customer_id IN (1,2);
UPDATE customer SET bonus_balance=100 WHERE customer_id IN (1,2);
COMMIT;
