SET search_path TO lab_cosmetics;
CREATE OR REPLACE FUNCTION redeem_locked(cid int, amount numeric)
RETURNS boolean LANGUAGE plpgsql SET search_path TO lab_cosmetics AS $$
DECLARE b numeric;
BEGIN
    IF amount IS NULL OR amount <= 0 OR amount <> round(amount,2) THEN RAISE EXCEPTION 'Invalid amount'; END IF;
    SELECT bonus_balance INTO b FROM customer WHERE customer_id=cid FOR UPDATE;
    IF NOT FOUND OR b<amount THEN RETURN false; END IF;
    UPDATE customer SET bonus_balance=b-amount WHERE customer_id=cid;
    INSERT INTO bonus_operation(customer_id,op_type,bonus_amount,balance_after) VALUES(cid,'redemption',amount,b-amount);
    RETURN true;
END $$;
CREATE OR REPLACE FUNCTION redeem_atomic(cid int, amount numeric)
RETURNS boolean LANGUAGE plpgsql SET search_path TO lab_cosmetics AS $$
BEGIN
    IF amount IS NULL OR amount <= 0 OR amount <> round(amount,2) THEN RAISE EXCEPTION 'Invalid amount'; END IF;
    WITH debit AS (
        UPDATE customer SET bonus_balance=bonus_balance-amount
        WHERE customer_id=cid AND bonus_balance>=amount
        RETURNING customer_id,bonus_balance
    )
    INSERT INTO bonus_operation(customer_id,op_type,bonus_amount,balance_after)
        SELECT customer_id,'redemption',amount,bonus_balance FROM debit;
    RETURN FOUND;
END $$;
