import psycopg2
from faker import Faker
import random
from datetime import datetime, timedelta

# Настройки подключения
DB_CONFIG = {
    "dbname": "postgres",
    "user": "postgres",
    "password": "0786",
    "host": "localhost",
    "port": "5432"
}

fake = Faker('ru_RU')

REAL_BRANDS = [
    ("Chanel", "Франция", "Люксовая декоративная косметика и селективная парфюмерия"),
    ("Dior", "Франция", "Премиальный уход, макияж и парфюмерия"),
    ("Byredo", "Швеция", "Нишевая парфюмерия и минималистичный уход"),
    ("CosRX", "Южная Корея", "Инновационные сыворотки и уход для проблемной кожи"),
    ("Kiko Milano", "Италия", "Профессиональная декоративная косметика по доступной цене"),
    ("MAC", "Канада", "Профессиональная косметика для визажистов"),
    ("Estee Lauder", "США", "Антивозрастной уход и классическая парфюмерия"),
    ("Clinique", "США", "Гипоаллергенная косметика, проверенная дерматологами"),
    ("Shiseido", "Япония", "Передовые японские технологии в уходе за кожей"),
    ("L'Oreal Paris", "Франция", "Масс-маркет косметика мирового уровня"),
    ("NYX", "США", "Яркая и трендовая декоративная косметика"),
    ("Clarins", "Франция", "Растительные экстракты и масла в уходе за лицом и телом"),
    ("The Ordinary", "Канада", "Минималистичный уход с высокой концентрацией активов"),
    ("CeraVe", "США", "Аптечная косметика с керамидами для восстановления барьера"),
    ("La Roche-Posay", "Франция", "Дерматологический уход для чувствительной кожи"),
    ("Vichy", "Франция", "Косметика на основе вулканической термальной воды"),
    ("Tom Ford", "США", "Эксклюзивная парфюмерия и люксовый макияж"),
    ("Jo Malone", "Великобритания", "Одеколоны, парфюмерия и ароматы для дома"),
    ("Zielinski & Rozen", "Израиль", "Крафтовая парфюмерия и уход за телом"),
    ("Art&Fact", "Россия", "Эффективная косметика с понятными составами")
]

REAL_CATEGORIES = [
    ('Уход за лицом (кремы и гели)', 6, False),
    ('Сыворотки и эссенции', 6, False),
    ('Очищение и демакияж', 12, False),
    ('Тонизирование', 12, False),
    ('Маски и патчи', 6, False),
    ('Тональные средства и пудры', 12, False),
    ('Декоративная косметика для губ', 12, False),
    ('Декоративная косметика для глаз', 6, False),
    ('Румяна, скульпторы, хайлайтеры', 24, False),
    ('Парфюмерная вода', 36, False),
    ('Туалетная вода и одеколоны', 36, False),
    ('Уход за волосами (шампуни и бальзамы)', 12, False),
    ('Стайлинг для волос', 24, False),
    ('Уход за телом', 12, False),
    ('Косметические аксессуары и кисти', None, True)
]

PROD_TYPES = [
    'Увлажняющий крем', 'Ночной восстанавливающий крем', 'Сыворотка для лица', 
    'Очищающий тоник', 'Пенка для умывания', 'Гидрофильное масло', 
    'Тканевая маска', 'Тональный крем', 'BB-крем', 'Консилер', 
    'Матовая помада', 'Увлажняющий блеск для губ', 'Тушь для ресниц', 
    'Палетка теней', 'Парфюмерная вода', 'Бессульфатный шампунь', 
    'Питательный кондиционер', 'Гель для душа', 'Скраб для тела', 'Набор кистей'
]

PROD_LINES = [
    'Hydra Boost', 'Anti-Age Pro', 'Glow Perfect', 'Velvet Touch', 
    'Pure Clean', 'Aqua Bomb', 'Matte Control', 'Volume Express', 
    'Nude Palette', 'Intense Repair', 'Silk Touch', 'Essential', 
    'Pro-Collagen', 'Vitamin C', 'Hyaluronic', 'Botanical', 'Sensual'
]

REAL_SUPPLIERS = [
    ("ООО «Бьюти Импорт Групп»", "+7(495)111-22-33"),
    ("АО «Корея Косметикс Рус»", "+7(495)222-33-44"),
    ("ООО «Серебряная Груша Логистик»", "+7(495)333-44-55"),
    ("ООО «Парфюм-Стандарт»", "+7(495)444-55-66"),
    ("АО «Элит-Косметикс»", "+7(495)555-66-77"),
    ("ООО «Дерма-Фарм»", "+7(495)666-77-88"),
    ("ООО «Люкс Дистрибьюшн»", "+7(495)777-88-99"),
    ("ИП «Мейкап Трейд»", "+7(495)888-99-00"),
    ("ООО «Эко-Бьюти»", "+7(495)999-00-11"),
    ("АО «Глобал Косметикс»", "+7(495)000-11-22")
]

VARIANTS_LIST = [
    '15 мл', '30 мл', '50 мл', '100 мл', '200 мл', '250 мл', '400 мл',
    'Оттенок 01 Nude', 'Оттенок 02 Rose', 'Оттенок 03 Classic Red', 
    'Оттенок 04 Peach', 'Оттенок 05 Berry', 'Тон 10 Porcelain', 
    'Тон 20 Ivory', 'Тон 30 Beige', 'Универсальный', 'Набор 3 шт.', 'Набор 5 шт.'
]

# ==========================================

def get_ids(cur, table, pk):
    cur.execute(f"SELECT {pk} FROM {table}")
    return [r[0] for r in cur.fetchall()]

def setup_database():
    conn = psycopg2.connect(**DB_CONFIG)
    conn.autocommit = False
    cur = conn.cursor()

    try:
        print("1. Очистка, создание схемы и базовая загрузка...")
        with open('01_schema.sql', 'r', encoding='utf-8') as f: cur.execute(f.read())
        with open('02_seed_data.sql', 'r', encoding='utf-8') as f: cur.execute(f.read())
        try:
            with open('insert_data.sql', 'r', encoding='utf-8') as f: cur.execute(f.read())
        except Exception as e:
            print(f"Базовые данные не загружены: {e}")

        print("2. Генерация справочников и товаров (реалистичные данные)...")
        
        # Бренды (из реального списка)
        for name, country, desc in REAL_BRANDS:
            cur.execute("INSERT INTO brand (name, country, description) VALUES (%s, %s, %s) ON CONFLICT DO NOTHING", 
                        (name, country, desc))
        brand_ids = get_ids(cur, 'brand', 'brand_id')

        # Категории (из реального списка)
        for name, pao, ret in REAL_CATEGORIES:
            cur.execute("INSERT INTO product_category (name, pao_months, returnable_after_opening) VALUES (%s, %s, %s) ON CONFLICT DO NOTHING", 
                        (name, pao, ret))
        cat_ids = get_ids(cur, 'product_category', 'category_id')

        # Модели (60 реалистичных комбинаций)
        for i in range(60):
            brand_id = random.choice(brand_ids)
            sku = f"MDL-{fake.unique.random_number(digits=6)}-{i}"
            
            # Генерируем красивое название: "Увлажняющий крем Hydra Boost"
            model_name = f"{random.choice(PROD_TYPES)} {random.choice(PROD_LINES)}"
            
            cur.execute("INSERT INTO product_model (brand_id, model_sku, name, description) VALUES (%s, %s, %s, %s) RETURNING model_id",
                        (brand_id, sku, model_name, fake.text(max_nb_chars=70)))
            model_id = cur.fetchone()[0]
            
            cur.execute("INSERT INTO model_category (model_id, category_id, is_primary) VALUES (%s, %s, %s) ON CONFLICT DO NOTHING",
                        (model_id, random.choice(cat_ids), True))
        model_ids = get_ids(cur, 'product_model', 'model_id')

        # Варианты (120)
        for i in range(120):
            model_id = random.choice(model_ids)
            v_sku = f"VAR-{fake.unique.random_number(digits=7)}-{i}"
            vol = random.choice(VARIANTS_LIST)
            cur.execute("""
                INSERT INTO product_variant (model_id, variant_sku, size_color_volume, barcode, status) 
                VALUES (%s, %s, %s, %s, 'active') ON CONFLICT DO NOTHING
            """, (model_id, v_sku, vol, str(fake.unique.ean13())))
        variant_ids = get_ids(cur, 'product_variant', 'variant_id')

        # Сертификаты (20)
        for i in range(20):
            issue = fake.date_between(start_date='-2y', end_date='today')
            exp = issue + timedelta(days=1000)
            cur.execute("INSERT INTO certificate (cert_number, issue_date, expiry_date, status) VALUES (%s, %s, %s, 'valid') RETURNING certificate_id",
                        (f"ЕАЭС RU Д-{fake.unique.random_number(digits=6)}-{i}", issue, exp))
            cert_id = cur.fetchone()[0]
            
            cur.execute("INSERT INTO category_certification (category_id, certificate_id, is_mandatory) VALUES (%s, %s, %s) ON CONFLICT DO NOTHING",
                        (random.choice(cat_ids), cert_id, True))
            cur.execute("INSERT INTO variant_certification (variant_id, certificate_id, inclusion_date) VALUES (%s, %s, %s) ON CONFLICT DO NOTHING",
                        (random.choice(variant_ids), cert_id, issue))

        print("3. Генерация поставок и складов...")
        
        # Поставщики (из реального списка)
        for i, (name, phone) in enumerate(REAL_SUPPLIERS):
            cur.execute("INSERT INTO supplier (name, requisites, contact_info, cooperation_status) VALUES (%s, %s, %s, 'active') RETURNING supplier_id",
                        (name, f"ИНН {fake.unique.random_number(digits=12)}-{i}", phone))
        supply_vendors = get_ids(cur, 'supplier', 'supplier_id')

        # Поставки (40)
        for i in range(40):
            cur.execute("INSERT INTO supply (supplier_id, invoice_number, supply_date) VALUES (%s, %s, %s) RETURNING supply_id",
                        (random.choice(supply_vendors), f"INV-{fake.unique.random_number(digits=7)}-{i}", fake.date_between(start_date='-1y', end_date='today')))
        supply_ids = get_ids(cur, 'supply', 'supply_id')

        # Партии (100)
        for _ in range(100):
            prod_date = fake.date_between(start_date='-1y', end_date='today')
            exp_date = prod_date + timedelta(days=random.randint(300, 1000))
            cur.execute("""
                INSERT INTO batch (variant_id, supply_id, batch_number, production_date, initial_quantity, expiration_date, status) 
                VALUES (%s, %s, %s, %s, %s, %s, 'active')
            """, (random.choice(variant_ids), random.choice(supply_ids), f"B-{fake.unique.random_number(digits=6)}", prod_date, random.randint(50, 500), exp_date))
        batch_ids = get_ids(cur, 'batch', 'batch_id')

        # Магазины и консультанты (10 магазинов, 50 консультантов)
        for _ in range(10):
            cur.execute("INSERT INTO store (address, format, status) VALUES (%s, %s, 'open') RETURNING store_id",
                        (fake.address(), random.choice(['flagship', 'standard', 'corner'])))
        store_ids = get_ids(cur, 'store', 'store_id')

        for _ in range(50):
            cur.execute("INSERT INTO consultant (store_id, full_name, contact_info, specialization, status) VALUES (%s, %s, %s, %s, 'active')",
                        (random.choice(store_ids), fake.name(), fake.phone_number(), random.choice(['Визажист', 'Парфюмер', 'Эксперт ухода', 'Косметолог'])))
        consultant_ids = get_ids(cur, 'consultant', 'consultant_id')

        # Остатки на складе (200 привязок)
        for _ in range(200):
            cur.execute("""
                INSERT INTO batch_stock (batch_id, store_id, quantity, reserved_quantity) 
                VALUES (%s, %s, %s, %s) ON CONFLICT DO NOTHING
            """, (random.choice(batch_ids), random.choice(store_ids), random.randint(10, 200), random.randint(0, 5)))
        stock_ids = get_ids(cur, 'batch_stock', 'stock_id')

        print("4. Генерация МАССОВЫХ операционных данных (Клиенты, Продажи)...")

        # Покупатели (1000)
        print("   -> Создаем 1000 покупателей...")
        for i in range(1000):
            cur.execute("INSERT INTO customer (full_name, phone, email, bonus_balance) VALUES (%s, %s, %s, %s) ON CONFLICT DO NOTHING",
                        (fake.name(), f"+7{fake.unique.random_number(digits=10)}-{i}", fake.email(), random.uniform(0, 3000)))
        customer_ids = get_ids(cur, 'customer', 'customer_id')

        # Рекомендации (200)
        print("   -> Создаем 200 рекомендаций...")
        for _ in range(200):
            cur.execute("INSERT INTO recommendation (consultant_id, customer_id, reason_comment) VALUES (%s, %s, %s) RETURNING recommendation_id",
                        (random.choice(consultant_ids), random.choice(customer_ids), fake.sentence()))
            rec_id = cur.fetchone()[0]
            cur.execute("INSERT INTO recommendation_item (recommendation_id, variant_id, usage_comment, priority) VALUES (%s, %s, %s, %s) ON CONFLICT DO NOTHING",
                        (rec_id, random.choice(variant_ids), fake.sentence(), random.randint(1,3)))
        rec_ids = get_ids(cur, 'recommendation', 'recommendation_id')

        # Тестеры и Списания (по 40)
        for _ in range(40):
            cur.execute("""
                INSERT INTO tester (stock_id, store_id, opened_date, expiration_date, current_balance, status) 
                VALUES (%s, %s, %s, %s, %s, 'in_use') ON CONFLICT DO NOTHING
            """, (random.choice(stock_ids), random.choice(store_ids), fake.date_this_year(), fake.date_between(start_date='today', end_date='+1y'), random.randint(10, 90)))
            
            cur.execute("INSERT INTO write_off (stock_id, store_id, quantity, reason) VALUES (%s, %s, %s, %s)",
                        (random.choice(stock_ids), random.choice(store_ids), random.randint(1,3), fake.sentence()))

        # Продажи и позиции (1500)
        print("   -> Создаем 1500 чеков (продаж)...")
        sale_items_data = [] 
        for i in range(1500):
            dt = fake.date_time_between(start_date='-60d', end_date='now')
            amt = random.uniform(500, 25000)
            cur.execute("""
                INSERT INTO sale (customer_id, store_id, recommendation_id, receipt_number, sale_datetime, total_amount, status) 
                VALUES (%s, %s, %s, %s, %s, %s, 'completed') RETURNING sale_id
            """, (random.choice(customer_ids), random.choice(store_ids), random.choice(rec_ids + [None, None, None]), f"CHK-{fake.unique.random_number(digits=9)}-{i}", dt, amt))
            sale_id = cur.fetchone()[0]

            # Позиция продажи (1 или 2 товара в чеке)
            for _ in range(random.randint(1, 2)):
                cur.execute("""
                    INSERT INTO sale_item (sale_id, stock_id, variant_id, quantity, price, status) 
                    VALUES (%s, %s, %s, %s, %s, 'sold') RETURNING sale_item_id
                """, (sale_id, random.choice(stock_ids), random.choice(variant_ids), random.randint(1, 3), amt))
                sale_items_data.append((sale_id, cur.fetchone()[0], dt))

            # Начисляем бонусы за покупку
            cur.execute("INSERT INTO bonus_operation (customer_id, sale_id, op_type, bonus_amount, balance_after) VALUES (%s, %s, 'accrual', %s, %s)",
                        (random.choice(customer_ids), sale_id, amt * 0.05, amt * 0.05))

        # Возвраты (100)
        print("   -> Создаем 100 возвратов...")
        for sale_id, s_item_id, sale_dt in random.sample(sale_items_data, min(100, len(sale_items_data))):
            ret_dt = sale_dt + timedelta(days=random.randint(1, 14))
            cur.execute("INSERT INTO return_doc (sale_id, return_datetime, reason, status) VALUES (%s, %s, %s, 'completed') RETURNING return_id",
                        (sale_id, ret_dt, fake.sentence()))
            ret_id = cur.fetchone()[0]
            
            cur.execute("INSERT INTO return_item (return_id, sale_item_id, return_quantity, is_opened) VALUES (%s, %s, %s, %s) ON CONFLICT DO NOTHING",
                        (ret_id, s_item_id, 1, random.choice([True, False])))

            # Отмена бонусов за возврат
            cur.execute("INSERT INTO bonus_operation (customer_id, return_id, op_type, bonus_amount, balance_after) VALUES (%s, %s, 'return_cancellation', %s, %s)",
                        (random.choice(customer_ids), ret_id, random.uniform(10, 100), random.uniform(500, 1000)))

        conn.commit()
        print("База успешно заполнена огромным объемом реалистичных данных!")
        
    except Exception as e:
        conn.rollback()
        print(f"Ошибка при выполнении: {e}")
    finally:
        cur.close()
        conn.close()

if __name__ == "__main__":
    setup_database()
