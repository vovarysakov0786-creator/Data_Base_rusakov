BEGIN;
SET LOCAL client_min_messages = notice;

CREATE FUNCTION pg_temp.check_lab6(ok boolean, label text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    IF ok IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'FAIL: %', label;
    END IF;
END;
$$;

DO $$
DECLARE
    d date := statement_timestamp()::date;
    tag text := 'T' || substr(md5(random()::text || clock_timestamp()::text), 1, 18);
    br int; mdl int; cat1 int; cat2 int; v int; cert int;
    sup int; shipment int; shop int; buyer int;
    b1 int; b2 int; bq int; s1 int; s2 int;
    cart jsonb; sid int; total numeric; bonus numeric;
    item1 int; item2 int; rid int; refund numeric; reversed numeric;
    count_before bigint;
BEGIN
    INSERT INTO brand(name, country) VALUES (tag, 'Test') RETURNING brand_id INTO br;
    INSERT INTO product_model(brand_id, model_sku, name) VALUES (br, tag, tag)
        RETURNING model_id INTO mdl;
    INSERT INTO product_category(name, pao_months, returnable_after_opening)
        VALUES (tag || '-a', 3, true) RETURNING category_id INTO cat1;
    INSERT INTO product_category(name, pao_months, returnable_after_opening)
        VALUES (tag || '-b', 1, false) RETURNING category_id INTO cat2;
    INSERT INTO model_category(model_id, category_id) VALUES (mdl, cat1), (mdl, cat2);
    INSERT INTO product_variant(model_id, variant_sku, size_color_volume, barcode, unit_price)
        VALUES (mdl, tag, '10 ml', tag, 0.34) RETURNING variant_id INTO v;
    INSERT INTO certificate(cert_number, issue_date, expiry_date) VALUES (tag, d - 30, d)
        RETURNING certificate_id INTO cert;
    INSERT INTO category_certification(category_id, certificate_id) VALUES (cat1, cert);
    INSERT INTO supplier(name, requisites, contact_info) VALUES (tag, tag, tag)
        RETURNING supplier_id INTO sup;
    INSERT INTO supply(supplier_id, invoice_number) VALUES (sup, tag) RETURNING supply_id INTO shipment;
    INSERT INTO store(address, format) VALUES (tag, 'standard') RETURNING store_id INTO shop;
    INSERT INTO customer(full_name, phone) VALUES (tag, tag) RETURNING customer_id INTO buyer;

    BEGIN
        INSERT INTO batch(variant_id, supply_id, batch_number, production_date, initial_quantity, expiration_date)
            VALUES (v, shipment, 'no-cert', d - 60, 10, d + 60);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL T1: ожидался отказ без сертификата';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE '%не прикреплён к варианту%', 'T1: причина отказа');
    END;
    INSERT INTO batch(variant_id, supply_id, batch_number, production_date, initial_quantity, expiration_date, status)
        VALUES (v, shipment, 'quarantine', d - 60, 10, d + 60, 'quarantine') RETURNING batch_id INTO bq;
    BEGIN
        UPDATE batch SET status = 'active' WHERE batch_id = bq;
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL T1: ожидался отказ при активации';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE '%не прикреплён к варианту%', 'T1: причина отказа UPDATE');
    END;
    PERFORM pg_temp.check_lab6((SELECT status = 'quarantine' FROM batch WHERE batch_id = bq), 'T1: статус сохранён');
    INSERT INTO variant_certification(variant_id, certificate_id, inclusion_date) VALUES (v, cert, d);
    UPDATE batch SET status = 'active' WHERE batch_id = bq;
    PERFORM pg_temp.check_lab6((SELECT status = 'active' FROM batch WHERE batch_id = bq), 'T1: партия активирована');
    
    BEGIN
        INSERT INTO batch(variant_id, supply_id, batch_number, production_date, initial_quantity, expiration_date)
            VALUES (v, shipment, 'mix-ok', d - 60, 10, d), (v, shipment, 'mix-expired', d - 60, 10, d - 1);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL T1: ожидался отказ для просроченной партии';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE '%просрочена%', 'T1: отказ из-за срока годности');
    END;
    PERFORM pg_temp.check_lab6(NOT EXISTS (SELECT 1 FROM batch WHERE supply_id = shipment AND batch_number IN ('mix-ok', 'mix-expired')), 'T1: массовая вставка откатилась');
    INSERT INTO batch(variant_id, supply_id, batch_number, production_date, initial_quantity, expiration_date)
        VALUES (v, shipment, 'early', d - 60, 10, d), (v, shipment, 'late', d - 60, 10, d + 60);
    SELECT batch_id INTO STRICT b1 FROM batch WHERE supply_id = shipment AND batch_number = 'early';
    SELECT batch_id INTO STRICT b2 FROM batch WHERE supply_id = shipment AND batch_number = 'late';
    RAISE NOTICE 'PASS T1 — допуск партий: INSERT, UPDATE, сроки и атомарность';
    INSERT INTO batch_stock(batch_id, store_id, quantity, reserved_quantity)
        VALUES (b1, shop, 3, 1) RETURNING stock_id INTO s1;
    INSERT INTO batch_stock(batch_id, store_id, quantity, reserved_quantity)
        VALUES (b2, shop, 5, 1) RETURNING stock_id INTO s2;

    INSERT INTO tester(stock_id, store_id, opened_date, current_balance, source_unit_code)
        VALUES (s1, shop, d, 10, tag || '-one'), (s2, shop, d, 10, tag || '-two'),
               (s2, shop, d, 10, tag || '-three');
    PERFORM pg_temp.check_lab6((SELECT quantity = 2 AND reserved_quantity = 1 FROM batch_stock WHERE stock_id = s1), 'T2: списана одна единица из ранней партии');
    PERFORM pg_temp.check_lab6((SELECT quantity = 3 AND reserved_quantity = 1 FROM batch_stock WHERE stock_id = s2), 'T2: списаны две единицы из одного остатка');
    PERFORM pg_temp.check_lab6((SELECT expiration_date = d FROM tester WHERE source_unit_code = tag || '-one'), 'T2: срок ограничен партией');
    PERFORM pg_temp.check_lab6((SELECT count(*) = 2 AND bool_and(expiration_date = (d + interval '1 month')::date)
        FROM tester WHERE source_unit_code IN (tag || '-two', tag || '-three')), 'T2: минимальный PAO');
    BEGIN
        INSERT INTO tester(stock_id, store_id, opened_date, current_balance) VALUES (s1, shop, d, 10);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL T2: ожидался отказ без кода';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE '%Не указан уникальный код%', 'T2: ошибка отсутствующего кода');
    END;
    BEGIN
        INSERT INTO tester(stock_id, store_id, opened_date, current_balance, source_unit_code)
            VALUES (s1, shop, d, 10, tag || '-four'), (s1, shop, d, 10, tag || '-five');
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL T2: ожидался отказ при достижении резерва';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE '%Нет свободных единиц%', 'T2: отказ при достижении резерва');
    END;
    PERFORM pg_temp.check_lab6((SELECT quantity = 2 AND reserved_quantity = 1 FROM batch_stock WHERE stock_id = s1)
        AND NOT EXISTS (SELECT 1 FROM tester WHERE source_unit_code IN (tag || '-four', tag || '-five')), 'T2: откат обеих вставок и изменения остатков');
    RAISE NOTICE 'PASS T2 — тестеры: PAO, резерв и атомарность массовой вставки';

    BEGIN
        CALL lab6_sell(shop, buyer, '[]'::jsonb, sid, total, bonus);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL P1: пустая корзина принята';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM = 'Корзина пуста', 'P1: ошибка пустой корзины');
    END;
    BEGIN
        CALL lab6_sell(shop, buyer, jsonb_build_array(jsonb_build_object('variant_id', v, 'quantity', 4)), sid, total, bonus);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL P1: продано сверх свободного остатка';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE 'Недостаточно товара:%не хватает 1 ед.%', 'P1: причина отказа');
    END;
    PERFORM pg_temp.check_lab6((SELECT quantity = 2 FROM batch_stock WHERE stock_id = s1)
        AND (SELECT quantity = 3 FROM batch_stock WHERE stock_id = s2)
        AND NOT EXISTS (SELECT 1 FROM sale WHERE customer_id = buyer)
        AND NOT EXISTS (SELECT 1 FROM bonus_operation WHERE customer_id = buyer), 'P1: неуспешная продажа не изменила данные');

    cart := jsonb_build_array(jsonb_build_object('variant_id', v, 'quantity', 1),
                              jsonb_build_object('variant_id', v, 'quantity', 2));
    CALL lab6_sell(shop, buyer, cart, sid, total, bonus);
    PERFORM pg_temp.check_lab6(total = 1.02 AND bonus = 0.05, 'P1: OUT total / bonus');
    PERFORM pg_temp.check_lab6((SELECT total_amount = 1.02 AND status = 'completed' FROM sale WHERE sale_id = sid), 'P1: документ продажи');
    SELECT sale_item_id INTO STRICT item1 FROM sale_item WHERE sale_id = sid AND stock_id = s1 AND quantity = 1 AND price = 0.34;
    SELECT sale_item_id INTO STRICT item2 FROM sale_item WHERE sale_id = sid AND stock_id = s2 AND quantity = 2 AND price = 0.34;
    PERFORM pg_temp.check_lab6(item1 < item2 AND (SELECT count(*) = 2 FROM sale_item WHERE sale_id = sid), 'P1: FEFO и группировка варианта');
    PERFORM pg_temp.check_lab6((SELECT count(*) = 2 AND bool_and(quantity = 1 AND reserved_quantity = 1)
        FROM batch_stock WHERE stock_id IN (s1, s2)), 'P1: резерв не продан');
    PERFORM pg_temp.check_lab6((SELECT bonus_balance = 0.05 AND bonus_debt = 0 FROM customer WHERE customer_id = buyer)
        AND (SELECT count(*) = 1 AND bool_and(bonus_amount = 0.05 AND balance_after = 0.05 AND debt_after = 0)
             FROM bonus_operation WHERE sale_id = sid AND op_type = 'accrual'), 'P1: начисление и бонусный журнал');
    RAISE NOTICE 'PASS P1 — продажа: отказ, группировка, FEFO, резерв и бонусы';

    UPDATE customer SET bonus_balance = 0 WHERE customer_id = buyer;
    UPDATE batch SET status = 'sold_out' WHERE batch_id = b1;
    CALL lab6_return(item1, 1, '  test reason  ', 'sealed', rid, refund, reversed);
    PERFORM pg_temp.check_lab6(refund = 0.34 AND reversed = 0.02, 'P2: сумма и бонус первого возврата');
    PERFORM pg_temp.check_lab6((SELECT status = 'active' FROM batch WHERE batch_id = b1)
        AND (SELECT quantity = 2 FROM batch_stock WHERE stock_id = s1)
        AND (SELECT status = 'returned' FROM sale_item WHERE sale_item_id = item1)
        AND (SELECT status = 'partially_returned' FROM sale WHERE sale_id = sid)
        AND (SELECT status = 'completed' AND reason = 'test reason' FROM return_doc WHERE return_id = rid)
        AND (SELECT batch_status = 'restored' AND NOT is_opened FROM return_item WHERE return_id = rid AND sale_item_id = item1)
        AND NOT EXISTS (SELECT 1 FROM write_off WHERE return_id = rid), 'P2: восстановление товара и статусы');
    PERFORM pg_temp.check_lab6((SELECT bonus_balance = 0 AND bonus_debt = 0.02 FROM customer WHERE customer_id = buyer), 'P2: образовался бонусный долг');

    SELECT count(*) INTO count_before FROM return_doc WHERE sale_id = sid;
    BEGIN
        CALL lab6_return(item1, 1, 'over return', 'sealed', rid, refund, reversed);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'FAIL P2: превышено проданное количество';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        PERFORM pg_temp.check_lab6(SQLERRM LIKE 'Превышено проданное количество:%', 'P2: отказ повторного возврата');
    END;
    PERFORM pg_temp.check_lab6((SELECT count(*) = count_before FROM return_doc WHERE sale_id = sid)
        AND (SELECT quantity = 2 FROM batch_stock WHERE stock_id = s1)
        AND (SELECT bonus_debt = 0.02 FROM customer WHERE customer_id = buyer), 'P2: отказ не изменил данные');

    CALL lab6_return(item2, 1, 'opened item', 'opened', rid, refund, reversed);
    PERFORM pg_temp.check_lab6(refund = 0.34 AND reversed = 0.01
        AND (SELECT status = 'partially_returned' FROM sale_item WHERE sale_item_id = item2)
        AND (SELECT batch_status = 'defect_write_off' AND is_opened FROM return_item WHERE return_id = rid AND sale_item_id = item2)
        AND (SELECT stock_id = s2 AND store_id = shop AND quantity = 1 FROM write_off WHERE return_id = rid)
        AND (SELECT quantity = 1 FROM batch_stock WHERE stock_id = s2), 'P2: вскрытый товар списан без изменения остатка');

    CALL lab6_return(item2, 1, 'final item', 'sealed', rid, refund, reversed);
    PERFORM pg_temp.check_lab6(refund = 0.34 AND reversed = 0.02
        AND (SELECT status = 'returned' FROM sale WHERE sale_id = sid)
        AND (SELECT status = 'returned' FROM sale_item WHERE sale_item_id = item2)
        AND (SELECT quantity = 2 FROM batch_stock WHERE stock_id = s2), 'P2: возврат ровно до лимита и закрытие продажи');
    PERFORM pg_temp.check_lab6((SELECT count(*) = 3 AND sum(bonus_amount) = 0.05 FROM bonus_operation
                              WHERE sale_id = sid AND op_type = 'return_cancellation')
        AND (SELECT bonus_balance = 0 AND bonus_debt = 0.05 FROM customer WHERE customer_id = buyer), 'P2: сумма частичных отмен равна начислению');
    RAISE NOTICE 'PASS P2 — возврат: восстановление, списание, лимит и округление бонусов';
    RAISE NOTICE 'PASS — все проверки пройдены';
END;
$$;

ROLLBACK;
