/*ЗАЯВКА № 1. Поиск заказов конкретного клиента*/

-- Исходный план (без индекса):
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE customer_id = 777;

-- Вариант 1: B-tree
CREATE INDEX idx_orders_customer_id_btree ON orders (customer_id);
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE customer_id = 777;
DROP INDEX idx_orders_customer_id_btree;

-- Вариант 2: Hash
CREATE INDEX idx_orders_customer_id_hash ON orders USING hash (customer_id);
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE customer_id = 777;
DROP INDEX idx_orders_customer_id_hash;

-- ВЫБОР: B-tree (универсален: =, IN, BETWEEN, ORDER BY; hash — только =).
CREATE INDEX idx_orders_customer_id ON orders (customer_id);

/*ЗАЯВКА № 2. Поиск по номеру заказа*/

-- Проверка существующих ограничений и индексов:
SELECT conname, contype FROM pg_constraint WHERE conrelid = 'orders'::regclass;
SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'orders';

-- План (ожидается Index Scan по уникальному индексу order_number):
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, order_number, status, total_amount
FROM orders WHERE order_number = 'WEB-00500000';


/*ЗАЯВКА № 3. Индекс игнорируется при массовой выборке*/

-- Без индекса:
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE status = 'delivered';

-- С индексом:
CREATE INDEX idx_orders_status ON orders (status);
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE status = 'delivered';
DROP INDEX idx_orders_status;

/*ЗАЯВКА № 4. Витрина самых дорогих заказов*/

-- Причина затрат: Sort по всей таблице перед LIMIT 20.
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, total_amount FROM orders ORDER BY total_amount DESC, order_id DESC LIMIT 20;

-- Индекс, соответствующий ORDER BY:
CREATE INDEX idx_orders_total_amount_desc ON orders (total_amount DESC, order_id DESC);

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, total_amount FROM orders ORDER BY total_amount DESC, order_id DESC LIMIT 20;
-- Ожидается: Index Scan / Index Only Scan БЕЗ узла Sort.

/*ЗАЯВКА № 5. Медленный поиск по календарной дате*/

-- Проблема: created_at::date = ... не использует индекс по created_at.
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, created_at, total_amount FROM orders
WHERE created_at::date = DATE '2025-05-10';

-- Способ 1: переписать запрос на диапазон (без нового индекса):
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, created_at, total_amount FROM orders
WHERE created_at >= DATE '2025-05-10'
  AND created_at <  DATE '2025-05-11';

-- Способ 2: индекс по выражению (если текст запроса менять нельзя):
CREATE INDEX idx_orders_created_date ON orders ((created_at::date));
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, created_at, total_amount FROM orders
WHERE created_at::date = DATE '2025-05-10';


/*ЗАЯВКА № 6. История заказов клиента*/

-- Стратегия 1: два отдельных индекса (как "пробовали") -> Sort остаётся.
-- Стратегия 2: составной индекс, покрывающий фильтр и сортировку:
CREATE INDEX idx_orders_customer_created
ON orders (customer_id, created_at DESC, order_id DESC);

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, customer_id, created_at, total_amount
FROM orders
WHERE customer_id = 777
ORDER BY created_at DESC, order_id DESC
LIMIT 20;
-- Ожидается: Index Scan БЕЗ узла Sort.

/*ЗАЯВКА № 7. Очередь отменённых заказов (частичный индекс)*/

-- Компактная структура:
CREATE INDEX idx_orders_cancelled_recent
ON orders (created_at DESC, order_id DESC)
WHERE status = 'cancelled';

-- Сравнение размеров:
SELECT pg_size_pretty(pg_relation_size('idx_orders_cancelled_recent')) AS partial_size;

CREATE INDEX idx_orders_full_recent ON orders (created_at DESC, order_id DESC);
SELECT pg_size_pretty(pg_relation_size('idx_orders_full_recent')) AS full_size;
DROP INDEX idx_orders_full_recent;

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, created_at, total_amount
FROM orders
WHERE status = 'cancelled'
ORDER BY created_at DESC, order_id DESC
LIMIT 50;
-- Ожидается: Index Scan по idx_orders_cancelled_recent.
-- ОГРАНИЧЕНИЕ: условие WHERE запроса должно точно совпадать с предикатом индекса.

/*ЗАЯВКА № 8. Поиск города без учёта регистра*/

-- Исходный (неэффективный) запрос:
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, delivery_city, created_at FROM orders
WHERE lower(delivery_city) = 'владивосток';

-- Вариант 1: индекс по выражению (сохраняет поведение):
CREATE INDEX idx_orders_city_lower ON orders (lower(delivery_city));
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, delivery_city, created_at FROM orders
WHERE lower(delivery_city) = 'владивосток';

-- Вариант 2: обычный индекс + нормализация на стороне приложения:
CREATE INDEX idx_orders_city ON orders (delivery_city);
-- Запрос: WHERE delivery_city = 'Владивосток';

-- ВЫБОР: вариант 1, если данные в смешанном регистре и менять запрос нельзя.
-- Вариант 2 проще, если данные уже в едином регистре.

/*ЗАЯВКА № 9. Поиск замечаний о возврате (подстрока)*/

-- B-tree НЕ ускоряет ILIKE '%возврат%'.
-- Подходящее расширение — pg_trgm:
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE INDEX idx_orders_comment_trgm ON orders USING gin (comment gin_trgm_ops);

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, comment FROM orders WHERE comment ILIKE '%возврат%';
-- Ожидается: Bitmap Index Scan по idx_orders_comment_trgm.

/*ЗАЯВКА № 10. Маркетинговая кампания (JSONB) */

-- B-tree по JSONB не поддерживает оператор @>. Нужен GIN:
CREATE INDEX idx_orders_metadata_gin ON orders USING gin (metadata);

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, metadata, total_amount FROM orders
WHERE metadata @> '{"campaign":"VIP"}':jsonb;
-- Ожидается: Bitmap Index Scan по idx_orders_metadata_gin.


/*ЗАЯВКА № 11. Чтение только нужных полей (Index Only Scan)*/

CREATE INDEX idx_orders_customer_created_covering ON orders (customer_id, created_at);

EXPLAIN (ANALYZE, BUFFERS)
SELECT customer_id, created_at FROM orders WHERE customer_id = 777;
-- Смотрим строку Heap Fetches.

VACUUM orders;  -- обновляет карту видимости

EXPLAIN (ANALYZE, BUFFERS)
SELECT customer_id, created_at FROM orders WHERE customer_id = 777;
-- Heap Fetches должен упасть -> истинный Index Only Scan.

/*ЗАЯВКА № 12. Слишком глубокая пагинация (keyset pagination)*/

-- Медленно: OFFSET 500000
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, order_number FROM orders ORDER BY order_id LIMIT 20 OFFSET 500000;

-- Определяем курсор (один раз):
SELECT order_id FROM orders ORDER BY order_id OFFSET 500000 LIMIT 1;
-- Допустим, вернулось 500777. Тогда:
EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, order_number FROM orders
WHERE order_id > 500777
ORDER BY order_id
LIMIT 20;
-- Число обработанных строк: ~20 вместо ~500020.

/*ЗАЯВКА № 13. Загрузка заказов выбранных покупателей*/

-- План без индекса на orders.customer_id (вероятно Hash Join + Seq Scan):
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.customer_id, o.total_amount
FROM customers AS c
JOIN orders AS o ON o.customer_id = c.customer_id
WHERE c.customer_id IN (101, 202, 303, 404, 505);

-- Индекс на внешнем ключе:
CREATE INDEX idx_orders_customer_id_fk ON orders (customer_id);

EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.customer_id, o.total_amount
FROM customers AS c
JOIN orders AS o ON o.customer_id = c.customer_id
WHERE c.customer_id IN (101, 202, 303, 404, 505);


/*ЗАЯВКА № 14. Почему ускорение чтения замедлило запись?*/

-- Две одинаковые таблицы:
CREATE TABLE write_target_no_idx   (LIKE orders INCLUDING ALL);
CREATE TABLE write_target_many_idx (LIKE orders INCLUDING ALL);

-- Убираем лишние индексы из первой (кроме PK, если нужен):
-- (при необходимости: ALTER TABLE write_target_no_idx DROP CONSTRAINT ...;)

-- Во второй создаём несколько индексов:
CREATE INDEX idx_wt_customer ON write_target_many_idx (customer_id);
CREATE INDEX idx_wt_status   ON write_target_many_idx (status);
CREATE INDEX idx_wt_created  ON write_target_many_idx (created_at);

-- Замер без индексов:
\timing on
EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO write_target_no_idx
SELECT * FROM orders WHERE order_id BETWEEN 50001 AND 55000;
SELECT pg_current_wal_lsn();

-- Замер с индексами:
EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO write_target_many_idx
SELECT * FROM orders WHERE order_id BETWEEN 50001 AND 55000;
SELECT pg_current_wal_lsn();

-- Анализ использования индексов:
SELECT indexrelname, idx_scan
FROM pg_stat_user_indexes
WHERE relname = 'orders';