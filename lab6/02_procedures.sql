ALTER TABLE customer
    ADD COLUMN IF NOT EXISTS bonus_debt numeric(10,2) NOT NULL DEFAULT 0
        CHECK (bonus_debt >= 0),
    DROP CONSTRAINT IF EXISTS lab6_customer_bonus_net,
    ADD CONSTRAINT lab6_customer_bonus_net
        CHECK (bonus_balance = 0 OR bonus_debt = 0);

ALTER TABLE bonus_operation
    ADD COLUMN IF NOT EXISTS debt_after numeric(10,2) NOT NULL DEFAULT 0
        CHECK (debt_after >= 0),
    DROP CONSTRAINT IF EXISTS lab6_operation_bonus_net,
    ADD CONSTRAINT lab6_operation_bonus_net
        CHECK (balance_after = 0 OR debt_after = 0);

ALTER TABLE bonus_operation
    DROP CONSTRAINT IF EXISTS bonus_operation_bonus_amount_check,
    DROP CONSTRAINT IF EXISTS lab6_bonus_amount,
    ADD CONSTRAINT lab6_bonus_amount
        CHECK (bonus_amount > 0 OR
               (bonus_amount = 0 AND op_type IN ('accrual', 'return_cancellation')));

CREATE OR REPLACE procedure lab6_sell(IN p_store integer, IN p_customer integer, IN p_items jsonb,
                           OUT o_sale_id integer, OUT o_total numeric, OUT o_bonus numeric)
LANGUAGE plpgsql AS $$
DECLARE
    v_day date := statement_timestamp()::date;
    v_line jsonb;
    v_req record;
    v_stock record;
    v_remaining bigint;
    v_take integer;
    v_price numeric;
    v_problem text;
    v_net numeric;
    v_balance numeric;
    v_debt numeric;
BEGIN
    IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Позиции должны быть JSON-массивом';
    END IF;
    IF jsonb_array_length(p_items) = 0 THEN RAISE EXCEPTION 'Корзина пуста'; END IF;
    FOR v_line IN SELECT value FROM jsonb_array_elements(p_items) LOOP
        IF jsonb_typeof(v_line) IS DISTINCT FROM 'object'
           OR jsonb_typeof(v_line->'variant_id') IS DISTINCT FROM 'number'
           OR jsonb_typeof(v_line->'quantity') IS DISTINCT FROM 'number'
           OR coalesce(v_line->>'variant_id','') !~ '^[1-9][0-9]{0,9}$'
           OR coalesce(v_line->>'quantity','') !~ '^[1-9][0-9]{0,9}$' THEN
            RAISE EXCEPTION 'Ожидаются целые положительные variant_id и quantity: %', v_line;
        END IF;
        IF (v_line->>'variant_id')::bigint > 2147483647 OR (v_line->>'quantity')::bigint > 2147483647 THEN
            RAISE EXCEPTION 'Идентификатор или количество вне диапазона integer: %', v_line;
        END IF;
    END LOOP;
    PERFORM 1 FROM store WHERE store_id = p_store AND status = 'open' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Магазин % не найден или не открыт', p_store; END IF;
    SELECT bonus_balance - bonus_debt INTO v_net FROM customer WHERE customer_id = p_customer FOR NO KEY UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Покупатель % не найден', p_customer; END IF;

    INSERT INTO sale(customer_id, store_id, receipt_number, sale_datetime, total_amount)
    VALUES (p_customer, p_store, 'LAB6-' || nextval('lab6_receipt_seq'), statement_timestamp(), 0)
    RETURNING sale_id INTO o_sale_id;
    o_total := 0;
    FOR v_req IN
        SELECT x.variant_id, sum(x.quantity) AS quantity
        FROM jsonb_to_recordset(p_items) AS x(variant_id integer, quantity integer)
        GROUP BY x.variant_id ORDER BY x.variant_id
    LOOP
        SELECT unit_price INTO v_price FROM product_variant
        WHERE variant_id = v_req.variant_id AND status = 'active' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Вариант % не найден или недоступен', v_req.variant_id; END IF;
        IF v_price IS NULL THEN RAISE EXCEPTION 'Не задана цена варианта %', v_req.variant_id; END IF;
        v_problem := lab6_cert_problem(v_req.variant_id, v_day);
        IF v_problem IS NOT NULL THEN
            RAISE EXCEPTION 'Вариант % нельзя продать: %', v_req.variant_id, v_problem;
        END IF;
        v_remaining := v_req.quantity;

        FOR v_stock IN
            SELECT bs.stock_id, b.batch_id
            FROM batch b JOIN batch_stock bs USING (batch_id)
            WHERE b.variant_id = v_req.variant_id AND bs.store_id = p_store
              AND b.status = 'active' AND b.expiration_date >= v_day
	ORDER BY b.expiration_date, b.batch_id
	FOR SHARE OF b
		LOOP
			SELECT least(v_remaining, quantity - coalesce(reserved_quantity, 0)) INTO v_take
			FROM batch_stock WHERE stock_id = v_stock.stock_id
			AND batch_id = v_stock.batch_id AND store_id = p_store FOR NO KEY UPDATE;
			IF NOT FOUND OR v_take <= 0 THEN CONTINUE; END IF;
				UPDATE batch_stock SET quantity = quantity - v_take, last_modified = statement_timestamp()
				WHERE stock_id = v_stock.stock_id;
				INSERT INTO sale_item(sale_id, stock_id, variant_id, quantity, price)
				VALUES (o_sale_id, v_stock.stock_id, v_req.variant_id, v_take, v_price);
				o_total := o_total + v_take * v_price;
				v_remaining := v_remaining - v_take;
				EXIT WHEN v_remaining = 0;
END LOOP;
IF v_remaining > 0 THEN
	RAISE EXCEPTION 'Недостаточно товара: вариант %, не хватает % ед.', v_req.variant_id, v_remaining;
END IF;
    END LOOP;
UPDATE sale SET total_amount = o_total WHERE sale_id = o_sale_id;
o_bonus := round(o_total * 0.05, 2);
v_net := v_net + o_bonus;
UPDATE customer SET bonus_balance = greatest(v_net, 0), bonus_debt = greatest(-v_net, 0)
WHERE customer_id = p_customer RETURNING bonus_balance, bonus_debt INTO v_balance, v_debt;
INSERT INTO bonus_operation(customer_id, sale_id, op_type, bonus_amount, balance_after, debt_after)
VALUES (p_customer, o_sale_id, 'accrual', o_bonus, v_balance, v_debt);
END;
$$;

CREATE OR REPLACE PROCEDURE lab6_return(IN p_sale_item integer, IN p_quantity integer,
	IN p_reason text, IN p_condition text,
	OUT o_return_id integer, OUT o_refund numeric, OUT o_bonus_reversed numeric)
LANGUAGE plpgsql AS $$
DECLARE
v_day date := statement_timestamp()::date;
v_sale sale%ROWTYPE;
v_item sale_item%ROWTYPE;
v_stock batch_stock%ROWTYPE;
v_batch batch%ROWTYPE;
v_sale_id integer;
v_customer_id integer;
v_returned bigint;
v_old_refund numeric;
v_awarded numeric;
v_before numeric;
v_after numeric;
v_net numeric;
v_balance numeric;
v_debt numeric;
v_restore boolean;
BEGIN
	IF p_quantity IS NULL OR p_quantity <= 0 OR p_reason IS NULL OR btrim(p_reason) = '' THEN
		RAISE EXCEPTION 'Нужны положительное количество и непустая причина';
    END IF;
IF p_condition IS NULL OR p_condition NOT IN ('sealed', 'opened', 'damaged_sealed', 'damaged_opened') THEN
	RAISE EXCEPTION 'Недопустимое состояние товара: %', p_condition;
    END IF;
SELECT s.sale_id, s.customer_id INTO v_sale_id, v_customer_id
FROM sale_item si JOIN sale s USING (sale_id) WHERE si.sale_item_id = p_sale_item;
IF NOT FOUND THEN RAISE EXCEPTION 'Позиция продажи % не найдена', p_sale_item; END IF;
	SELECT bonus_balance - bonus_debt INTO v_net FROM customer
	WHERE customer_id = v_customer_id FOR NO KEY UPDATE;
	SELECT * INTO v_sale FROM sale WHERE sale_id = v_sale_id FOR NO KEY UPDATE;
	IF NOT FOUND OR v_sale.status NOT IN ('completed','partially_returned') THEN
		RAISE EXCEPTION 'Продажа % недоступна для возврата', v_sale_id;
    END IF;
SELECT * INTO v_item FROM sale_item WHERE sale_item_id = p_sale_item AND sale_id = v_sale_id FOR NO KEY UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'Позиция продажи % не найдена', p_sale_item; END IF;
	SELECT coalesce(sum(ri.return_quantity),0) INTO v_returned
	FROM return_item ri JOIN return_doc rd USING (return_id)
	WHERE ri.sale_item_id = p_sale_item AND rd.status IN ('approved','completed');
	IF v_returned + p_quantity > v_item.quantity THEN
		RAISE EXCEPTION 'Превышено проданное количество: можно вернуть не более % ед.', v_item.quantity - v_returned;
    END IF;
SELECT * INTO v_stock FROM batch_stock WHERE stock_id = v_item.stock_id;
SELECT * INTO v_batch FROM batch WHERE batch_id = v_stock.batch_id FOR NO KEY UPDATE;
v_restore := p_condition NOT IN ('damaged_opened','damaged_sealed')
AND v_batch.status IN ('active','sold_out') AND v_batch.expiration_date >= v_day
AND NOT EXISTS (SELECT FROM product_variant v WHERE v.variant_id = v_item.variant_id AND v.status <> 'active')
AND lab6_cert_problem(v_item.variant_id, v_day) IS NULL
AND (p_condition <> 'opened' OR NOT EXISTS (
		SELECT FROM product_variant v JOIN model_category mc USING (model_id)
		JOIN product_category pc USING (category_id)
		WHERE v.variant_id = v_item.variant_id AND NOT pc.returnable_after_opening
));
    IF v_stock.store_id <> v_sale.store_id OR v_batch.variant_id <> v_item.variant_id THEN
	RAISE EXCEPTION 'Партия позиции % не соответствует продаже', p_sale_item;
    END IF;
IF v_restore AND v_batch.status = 'sold_out' THEN
	UPDATE batch SET status = 'active' WHERE batch_id = v_batch.batch_id;
    END IF;
INSERT INTO return_doc(sale_id, return_datetime, reason, status)
VALUES (v_sale_id, statement_timestamp(), btrim(p_reason), 'completed') RETURNING return_id INTO o_return_id;
INSERT INTO return_item(return_id, sale_item_id, return_quantity, is_opened, batch_status)
VALUES (o_return_id, p_sale_item, p_quantity, p_condition IN ('opened','damaged_opened'),
	CASE WHEN v_restore THEN 'restored' ELSE 'defect_write_off' END);
		IF v_restore THEN
			UPDATE batch_stock SET quantity = quantity + p_quantity, last_modified = statement_timestamp()
			WHERE stock_id = v_item.stock_id AND batch_id = v_batch.batch_id AND store_id = v_sale.store_id;
			IF NOT FOUND THEN RAISE EXCEPTION 'Исходный остаток позиции % изменился', p_sale_item; END IF;
			ELSE
        INSERT INTO write_off(stock_id, store_id, write_off_datetime, quantity, reason, return_id)
        VALUES (v_item.stock_id, v_sale.store_id, statement_timestamp(), p_quantity,
                format('Возврат %s (%s): %s', o_return_id, p_condition, btrim(p_reason)), o_return_id);
    END IF;
    UPDATE sale_item SET status = CASE WHEN v_returned + p_quantity = quantity THEN 'returned' ELSE 'partially_returned' END
    WHERE sale_item_id = p_sale_item;
    UPDATE sale SET status = CASE WHEN EXISTS (
        SELECT FROM sale_item WHERE sale_id = v_sale_id AND status <> 'returned'
    ) THEN 'partially_returned' ELSE 'returned' END WHERE sale_id = v_sale_id;

    o_refund := v_item.price * p_quantity;
    SELECT coalesce(sum(si.price * ri.return_quantity),0) INTO v_old_refund
    FROM sale_item si JOIN return_item ri USING (sale_item_id) JOIN return_doc rd USING (return_id)
    WHERE si.sale_id = v_sale_id AND rd.status IN ('approved','completed') AND rd.return_id <> o_return_id;
    SELECT coalesce(sum(bonus_amount),0) INTO v_awarded
    FROM bonus_operation WHERE sale_id = v_sale_id AND op_type = 'accrual';
    -- Используем фактически начисленные баллы. Разность накопительных округлений
    -- не даёт частичным возвратам отменить больше/меньше, чем полный возврат.
    IF v_sale.total_amount > 0 THEN
        v_before := round(v_awarded * least(v_old_refund, v_sale.total_amount) / v_sale.total_amount, 2);
        v_after := round(v_awarded * least(v_old_refund + o_refund, v_sale.total_amount) / v_sale.total_amount, 2);
        o_bonus_reversed := v_after - v_before;
    ELSE
        o_bonus_reversed := 0;
    END IF;
    v_net := v_net - o_bonus_reversed;
    UPDATE customer SET bonus_balance = greatest(v_net, 0), bonus_debt = greatest(-v_net, 0)
    WHERE customer_id = v_customer_id RETURNING bonus_balance, bonus_debt INTO v_balance, v_debt;
    INSERT INTO bonus_operation(customer_id, sale_id, return_id, op_type, bonus_amount, balance_after, debt_after)
    VALUES (v_customer_id, v_sale_id, o_return_id, 'return_cancellation', o_bonus_reversed, v_balance, v_debt);
END;
$$;
