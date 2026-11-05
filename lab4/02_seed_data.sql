BEGIN;

-- 1. Бренды (brand)
INSERT INTO brand (name, country, description) VALUES
('Chanel', 'Франция', 'Люксовая декоративная косметика и селективная парфюмерия'),
('Byredo', 'Швеция', 'Органическая уходовая косметика с северными ягодами и пептидами'),
('CosRX', 'Южная Корея', 'Инновационные сыворотки, кушоны и гидрофильные масла'),
('Art&Fact', 'Россия', 'Собственная торговая марка сети «Серебряная груша»'),
('Kiko Milano', 'Италия', 'Натуральный уход за волосами и телом на основе масел');

-- 2. Категории товаров (product_category)
INSERT INTO product_category (name, pao_months, returnable_after_opening) VALUES
('Уход за лицом (кремы и сыворотки)', 6, FALSE),
('Декоративная косметика для губ', 12, FALSE),
('Тональные средства и пудры', 12, FALSE),
('Парфюмерная вода', 36, FALSE),
('Уход за волосами', 12, FALSE),
('Косметические аксессуары и кисти', NULL, TRUE);

-- 3. Товарные модели (product_model)
INSERT INTO product_model (brand_id, model_sku, name, description) VALUES
(1, 'LDP-LIP-001', 'Помада бархатная Rouge Velours', 'Стойкая матовая помада с увлажняющим комплексом'),
(1, 'LDP-PRF-002', 'Парфюмерная вода Fleur d''Argent', 'Цветочно-восточный аромат с нотами груши и белого мускуса'),
(2, 'NP-CRM-001', 'Крем-гель для лица Arctic Hydra', 'Интенсивное увлажнение 72 часа для чувствительной кожи'),
(3, 'SG-SRM-001', 'Сыворотка с витамином C и ниацинамидом Glass Skin', 'Выравнивание тона и сияние кожи'),
(3, 'SG-CSH-002', 'Тональный кушон Glow Cushion SPF50', 'Легкое покрытие с защитой от ультрафиолета'),
(4, 'SPL-BRS-001', 'Набор профессиональных кистей Pro Brush Set', 'Синтетический таклоновый ворс премиум-класса'),
(5, 'BT-SHM-001', 'Бессульфатный шампунь Olive & Keratin', 'Восстановление поврежденных волос');

-- 4. Связь моделей и категорий (model_category)
INSERT INTO model_category (model_id, category_id, is_primary) VALUES
(1, 2, TRUE), (2, 4, TRUE), (3, 1, TRUE), (4, 1, TRUE), (5, 3, TRUE), (5, 1, FALSE), (6, 6, TRUE), (7, 5, TRUE);

-- 5. Варианты товаров (product_variant)
INSERT INTO product_variant (model_id, variant_sku, size_color_volume, barcode, status) VALUES
(1, 'LDP-LIP-001-01', 'Оттенок 01 Nude Rose, 3.5 г', '4607001001011', 'active'),
(1, 'LDP-LIP-001-02', 'Оттенок 02 Classic Red, 3.5 г', '4607001001028', 'active'),
(2, 'LDP-PRF-002-50', 'Флакон 50 мл', '4607001002018', 'active'),
(2, 'LDP-PRF-002-100', 'Флакон 100 мл', '4607001002025', 'active'),
(3, 'NP-CRM-001-50', 'Банка 50 мл', '4607002001010', 'active'),
(4, 'SG-SRM-001-30', 'Флакон с пипеткой 30 мл', '4607003001017', 'active'),
(5, 'SG-CSH-002-21', 'Тон 21 Light Beige, 15 г', '4607003002014', 'active'),
(5, 'SG-CSH-002-23', 'Тон 23 Natural Beige, 15 г', '4607003002021', 'active'),
(6, 'SPL-BRS-001-SET5', 'Набор 5 шт. в чехле', '4607004001016', 'active'),
(7, 'BT-SHM-001-250', 'Флакон 250 мл', '4607005001013', 'active');

-- 6. Сертификаты (certificate)
INSERT INTO certificate (cert_number, issue_date, expiry_date, status) VALUES
('ЕАЭС RU Д-FR.РА01.В.10001/24', '2024-01-15', '2028-01-15', 'valid'),
('ЕАЭС RU Д-SE.РА01.В.10002/24', '2024-03-10', '2028-03-10', 'valid'),
('ЕАЭС RU Д-KR.РА01.В.10003/24', '2024-05-01', '2028-05-01', 'valid'),
('ЕАЭС RU Д-RU.РА01.В.10004/24', '2024-06-20', '2029-06-20', 'valid'),
('ЕАЭС RU Д-IT.РА01.В.10005/24', '2024-02-01', '2028-02-01', 'valid');

-- 7. Сертификация категорий (category_certification)
INSERT INTO category_certification (category_id, certificate_id, is_mandatory) VALUES
(2, 1, TRUE), (4, 1, TRUE), (1, 2, TRUE), (1, 3, TRUE), (3, 3, TRUE), (6, 4, FALSE), (5, 5, TRUE);

-- 8. Сертификация вариантов (variant_certification)
INSERT INTO variant_certification (variant_id, certificate_id, inclusion_date) VALUES
(1, 1, '2024-01-20'), (2, 1, '2024-01-20'), (3, 1, '2024-01-20'), (4, 1, '2024-01-20'), (5, 2, '2024-03-15'),
(6, 3, '2024-05-05'), (7, 3, '2024-05-05'), (8, 3, '2024-05-05'), (9, 4, '2024-06-25'), (10, 5, '2024-02-10');

-- 9. Поставщики (supplier)
INSERT INTO supplier (name, requisites, contact_info, cooperation_status) VALUES
('ООО «Бьюти Импорт Групп»', 'ИНН 7701123456 / КПП 770101001', 'г. Москва, ул. Лесная, д. 5, +7(495)111-22-33', 'active'),
('АО «Корея Косметикс Рус»', 'ИНН 7702654321 / КПП 770201001', 'г. Москва, пр-т Мира, д. 102, +7(495)222-33-44', 'active'),
('ООО «Серебряная Груша Логистик»', 'ИНН 7703987654 / КПП 770301001', 'Московская обл., г. Химки, Складской пр., 1, +7(495)333-44-55', 'active');

-- 10. Поставки (supply)
INSERT INTO supply (supplier_id, invoice_number, supply_date) VALUES
(1, 'НКЛ-2025-001', '2025-01-15'),
(2, 'НКЛ-2025-002', '2025-01-20'),
(3, 'НКЛ-2025-003', '2025-02-01');

-- 11. Партии товаров (batch)
INSERT INTO batch (variant_id, supply_id, batch_number, production_date, initial_quantity, expiration_date, status) VALUES
(1, 1, 'BATCH-LDP-01A', '2024-11-01', 100, '2027-11-01', 'active'),
(2, 1, 'BATCH-LDP-02A', '2024-11-01', 100, '2027-11-01', 'active'),
(3, 1, 'BATCH-PRF-50A', '2024-10-15', 60,  '2028-10-15', 'active'),
(5, 1, 'BATCH-NP-01A',  '2024-12-01', 80,  '2027-06-01', 'active'),
(6, 2, 'BATCH-SG-SRM1', '2024-12-10', 120, '2027-12-10', 'active'),
(7, 2, 'BATCH-SG-CS21', '2024-12-15', 90,  '2027-12-15', 'active'),
(9, 3, 'BATCH-SPL-BR1', '2025-01-10', 50,  '2030-01-10', 'active'),
(10, 3, 'BATCH-BT-SH1', '2024-11-20', 100, '2027-11-20', 'active');

-- 12. Магазины (store)
INSERT INTO store (address, format, status) VALUES
('г. Москва, ул. Тверская, д. 15', 'flagship', 'open'),
('г. Москва, Ходынский б-р, д. 4', 'standard', 'open'),
('г. Санкт-Петербург, Невский пр-т, д. 54', 'flagship', 'open');

-- 13. Остатки партий в магазинах (batch_stock)
INSERT INTO batch_stock (batch_id, store_id, quantity, reserved_quantity, last_modified) VALUES
(1, 1, 45, 2, '2025-02-10 10:00:00'),
(2, 1, 48, 0, '2025-02-10 10:00:00'),
(3, 1, 25, 1, '2025-02-10 10:00:00'),
(4, 1, 35, 0, '2025-02-10 10:00:00'),
(5, 2, 60, 0, '2025-02-10 11:00:00'),
(6, 2, 40, 0, '2025-02-10 11:00:00'),
(7, 1, 20, 0, '2025-02-10 12:00:00'),
(8, 3, 50, 0, '2025-02-10 12:00:00');

-- 14. Тестеры (tester)
INSERT INTO tester (stock_id, store_id, opened_date, expiration_date, current_balance, status) VALUES
(1, 1, '2025-01-16', '2026-01-16', 85.00, 'in_use'),
(3, 1, '2025-01-16', '2028-01-16', 90.00, 'in_use'),
(5, 2, '2024-06-01', '2024-12-01', 10.00, 'written_off');

-- 15. Консультанты (consultant)
INSERT INTO consultant (store_id, full_name, contact_info, specialization, status) VALUES
(1, 'Смирнова Алина Викторовна', '+7(916)100-10-01, smirnova@silverpear.ru', 'Визажист-стилиcт', 'active'),
(1, 'Козлов Дмитрий Игоревич', '+7(916)100-10-02, kozlov@silverpear.ru', 'Парфюмерный сомелье', 'active'),
(2, 'Пак Елена Сергеевна', '+7(916)100-10-03, pak@silverpear.ru', 'Эксперт по корейскому уходу', 'active'),
(3, 'Волкова Мария Андреевна', '+7(921)200-20-01, volkova@silverpear.ru', 'Дермато-косметолог', 'active');

-- 16. Покупатели (customer)
INSERT INTO customer (full_name, phone, email, bonus_balance) VALUES
('Иванова Анна Павловна', '+79031112233', 'anna.ivanova@mail.ru', 450.00),
('Петрова Екатерина Олеговна', '+79032223344', 'ekaterina.p@yandex.ru', 1200.00),
('Соколов Артем Денисович', '+79033334455', 'artem.sokolov@gmail.com', 150.00);

-- 17. Рекомендации (recommendation)
INSERT INTO recommendation (consultant_id, customer_id, created_at, reason_comment) VALUES
(1, 1, '2025-02-12 14:10:00', 'Подбор дневного макияжа губ и кистей для нанесения'),
(2, 2, '2025-02-13 16:00:00', 'Подбор вечернего цветочного аромата в подарок');

-- 18. Состав рекомендации (recommendation_item)
INSERT INTO recommendation_item (recommendation_id, variant_id, usage_comment, priority) VALUES
(1, 1, 'Наносить на увлажненные губы, отлично подходит для дневного образа', 1),
(1, 9, 'Использовать скошенную кисть для четкого контура', 2),
(2, 3, 'Наносить на точки пульса, высокая стойкость до 10 часов', 1);

-- 19. Продажи (sale)
INSERT INTO sale (customer_id, store_id, recommendation_id, receipt_number, sale_datetime, total_amount, status) VALUES
(1, 1, 1, 'ЧЕК-2025-00001', '2025-02-12 14:35:00', 6700.00, 'partially_returned'),
(2, 1, 2, 'ЧЕК-2025-00002', '2025-02-13 16:25:00', 9500.00, 'completed');

-- 20. Позиции продаж (sale_item)
INSERT INTO sale_item (sale_id, stock_id, variant_id, quantity, price, status) VALUES
(1, 1, 1, 1, 3200.00, 'sold'),
(1, 7, 9, 1, 3500.00, 'returned'),
(2, 3, 3, 1, 9500.00, 'sold');

-- 21. Возвраты (return_doc)
INSERT INTO return_doc (sale_id, return_datetime, reason, status) VALUES
(1, '2025-02-14 12:00:00', 'Не подошел размер чехла для кистей, упаковка сохранена', 'completed');

-- 22. Позиции возврата (return_item)
INSERT INTO return_item (return_id, sale_item_id, return_quantity, is_opened, batch_status) VALUES
(1, 2, 1, TRUE, 'restored');

-- 23. Списания (write_off)
INSERT INTO write_off (stock_id, tester_id, store_id, write_off_datetime, quantity, reason) VALUES
(NULL, 3, 2, '2025-01-10 18:00:00', 1, 'Истечение нормативного срока использования тестера'),
(2, NULL, 1, '2025-02-05 15:30:00', 1, 'Повреждение футляра помады');

-- 24. Бонусные операции (bonus_operation)
INSERT INTO bonus_operation (customer_id, sale_id, return_id, op_datetime, op_type, bonus_amount, balance_after) VALUES
(1, 1, NULL, '2025-02-12 14:35:05', 'accrual', 335.00, 625.00),
(1, 1, 1,    '2025-02-14 12:01:00', 'return_cancellation', 175.00, 450.00),
(2, 2, NULL, '2025-02-13 16:25:05', 'accrual', 475.00, 1200.00);

COMMIT;
