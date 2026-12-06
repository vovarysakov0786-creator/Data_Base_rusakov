ALTER TABLE public.product_variant
    ADD COLUMN IF NOT EXISTS unit_price numeric(10,2)
    CHECK (unit_price >= 0 AND unit_price <> 'NaN'::numeric);
ALTER TABLE tester ADD column IF NOT EXISTS source_unit_code text UNIQUE
    CHECK (source_unit_code <> '' AND source_unit_code = btrim(source_unit_code));
ALTER TABLE tester ALTER COLUMN expiration_date SET DEFAULT 'infinity'::date;
ALTER TABLE write_off ADD column IF NOT EXISTS return_id integer UNIQUE
    REFERENCES return_doc(return_id) ON DELETE RESTRICT ON UPDATE CASCADE;
CREATE INDEX IF NOT EXISTS lab6_return_item_by_sale_item
    ON return_item(sale_item_id);

CREATE SEQUENCE IF NOT EXISTS lab6_receipt_seq;


CREATE OR REPLACE FUNCTION lab6_cert_problem(p_variant integer, p_day date)
RETURNS text LANGUAGE sql STABLE AS $$
    SELECT string_agg(format('%s: %s', q.cert_number, q.problem), '; ' ORDER BY q.cert_number)
    FROM (
        SELECT DISTINCT c.cert_number,
            CASE
                WHEN vc.variant_id IS NULL THEN 'не прикреплён к варианту'
                WHEN vc.inclusion_date > p_day THEN 'ещё не прикреплён на дату операции'
                WHEN c.status <> 'valid' THEN format('недействителен (статус %s)', c.status)
                WHEN c.issue_date > p_day THEN 'ещё не выдан'
                WHEN c.expiry_date < p_day THEN 'истёк срок действия'
            END AS problem
        FROM product_variant v
        JOIN model_category mc ON mc.model_id = v.model_id
        JOIN category_certification cc ON cc.category_id = mc.category_id AND cc.is_mandatory
        JOIN certificate c ON c.certificate_id = cc.certificate_id
        LEFT JOIN variant_certification vc ON vc.variant_id = v.variant_id
            AND vc.certificate_id = c.certificate_id
        WHERE v.variant_id = p_variant
    ) q
    WHERE q.problem IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION lab6_batch_admission() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_day date := statement_timestamp()::date;
    v_problem text;
BEGIN
    IF NEW.status <> 'active' THEN RETURN NEW; END IF;
    IF TG_OP = 'UPDATE' THEN
        IF OLD.status = 'active' AND NEW.variant_id = OLD.variant_id
           AND NEW.expiration_date = OLD.expiration_date THEN RETURN NEW; END IF;
    END IF;
    IF NEW.expiration_date < v_day THEN
        RAISE EXCEPTION 'Партия % просрочена (годна до %)', NEW.batch_id, NEW.expiration_date;
    END IF;
    v_problem := lab6_cert_problem(NEW.variant_id, v_day);
    IF v_problem IS NOT NULL THEN
        RAISE EXCEPTION 'Партия % не допущена к продаже: %', NEW.batch_id, v_problem;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS lab6_batch_admission_trg ON batch;
CREATE TRIGGER lab6_batch_admission_trg
BEFORE INSERT OR UPDATE OF status, variant_id, expiration_date ON batch
FOR EACH ROW EXECUTE FUNCTION lab6_batch_admission();

DROP TRIGGER IF EXISTS lab6_create_tester_trg ON tester;
CREATE OR REPLACE FUNCTION lab6_create_tester() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_day date := statement_timestamp()::date;
    v_batch batch%ROWTYPE;
    v_batch_id integer;
    v_store integer;
    v_pao integer;
    v_ends date;
BEGIN
    IF NEW.source_unit_code IS NULL THEN
        RAISE EXCEPTION 'Не указан уникальный код исходного экземпляра';
    END IF;
    IF NEW.opened_date IS NULL OR NEW.opened_date > v_day OR NEW.status IS DISTINCT FROM 'in_use' THEN
        RAISE EXCEPTION 'Новый тестер должен быть вскрыт не позднее сегодня и иметь статус in_use';
    END IF;
    SELECT batch_id, store_id INTO v_batch_id, v_store FROM batch_stock WHERE stock_id = NEW.stock_id;
    IF NOT FOUND OR v_store IS DISTINCT FROM NEW.store_id THEN
        RAISE EXCEPTION 'Остаток % не найден в магазине %', NEW.stock_id, NEW.store_id;
    END IF;
    SELECT * INTO v_batch FROM batch WHERE batch_id = v_batch_id FOR SHARE;
    IF NOT FOUND OR v_batch.status <> 'active' OR v_batch.expiration_date < v_day THEN
        RAISE EXCEPTION 'Партия % недоступна или просрочена', v_batch_id;
    END IF;
    IF NEW.opened_date < v_batch.production_date THEN
        RAISE EXCEPTION 'Дата вскрытия раньше даты производства партии %', v_batch_id;
    END IF;
    SELECT min(pc.pao_months) INTO v_pao
    FROM product_variant v JOIN model_category mc USING (model_id)
    JOIN product_category pc USING (category_id)
    WHERE v.variant_id = v_batch.variant_id;
    v_ends := v_batch.expiration_date;
    IF v_pao IS NOT NULL THEN
        v_ends := least(v_batch.expiration_date,
                        (NEW.opened_date + make_interval(months => v_pao))::date);
    END IF;
    IF v_ends < v_day THEN
        RAISE EXCEPTION 'Срок использования тестера уже истёк (%)', v_ends;
    END IF;
    UPDATE batch_stock
       SET quantity = quantity - 1, last_modified = statement_timestamp()
     WHERE stock_id = NEW.stock_id AND batch_id = v_batch_id AND store_id = NEW.store_id
       AND quantity > coalesce(reserved_quantity, 0);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Нет свободных единиц в остатке % для тестера', NEW.stock_id;
    END IF;
    UPDATE tester SET expiration_date = v_ends WHERE tester_id = NEW.tester_id;
    RETURN NULL;
END;
$$;

CREATE TRIGGER lab6_create_tester_trg
AFTER INSERT ON tester FOR EACH ROW EXECUTE FUNCTION lab6_create_tester();
