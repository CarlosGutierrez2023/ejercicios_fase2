-- Consultas de Selección (a, b, c)
-- a. Pedidos con cliente, tienda, total y fecha actual
SELECT o.order_id, c.full_name, s.store_name, 
       SUM(oi.quantity * oi.unit_price) AS order_total,
       SYSDATE AS fecha_consulta
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN stores s ON o.store_id = s.store_id
JOIN order_items oi ON o.order_id = oi.order_id
GROUP BY o.order_id, c.full_name, s.store_name, SYSDATE;

-- b. Primeros 12 pedidos por encima del promedio global
SELECT * FROM (
    SELECT o.order_id, SUM(oi.quantity * oi.unit_price) AS total, SYSDATE as fecha
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    GROUP BY o.order_id
    HAVING SUM(oi.quantity * oi.unit_price) > (
        SELECT AVG(SUM(quantity * unit_price)) 
        FROM order_items GROUP BY order_id
    )
    ORDER BY total DESC
) WHERE ROWNUM <= 12;

-- c. Tiendas y número de pedidos (LEFT JOIN para incluir tiendas sin ventas)
SELECT s.store_name, COUNT(o.order_id) AS num_pedidos, SYSDATE
FROM stores s
LEFT JOIN orders o ON s.store_id = o.store_id
GROUP BY s.store_name;



-- Optimización de Consulta (d)
-- Consulta Optimizada
SELECT c.full_name AS customer_name, 
       s.store_name, 
       SUM(oi.quantity * oi.unit_price) AS order_total,
       s.store_name AS city -- Asumiendo que se pedía el nombre de la tienda como ubicación
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN stores s ON o.store_id = s.store_id
JOIN order_items oi ON o.order_id = oi.order_id
GROUP BY c.full_name, s.store_name, o.order_id;



-- Particionamiento de ORDERS (4)
CREATE TABLE orders_part (
    order_id INTEGER,
    order_tms TIMESTAMP,
    customer_id INTEGER,
    order_status VARCHAR2(10),
    store_id INTEGER
)
PARTITION BY RANGE (order_tms) (
    PARTITION p2023 VALUES LESS THAN (TIMESTAMP '2024-01-01 00:00:00'),
    PARTITION p2024 VALUES LESS THAN (TIMESTAMP '2025-01-01 00:00:00'),
    PARTITION p_future VALUES LESS THAN (MAXVALUE)
);
-- Verificación:
SELECT partition_name, high_value FROM user_tab_partitions WHERE table_name = 'ORDERS_PART';




-- Procedimientos, Triggers y Funciones (5 - 13)
CREATE OR REPLACE PROCEDURE sp_update_prices_by_store(p_store_id IN INTEGER, p_percentage IN NUMBER) AS
BEGIN
    UPDATE products p
    SET p.unit_price = p.unit_price * (1 + (p_percentage/100))
    WHERE p.product_id IN (SELECT product_id FROM inventory WHERE store_id = p_store_id);
    COMMIT;
END;


-- Historial de Inventario (Trigger)
CREATE TABLE inventory_hist (
    inv_id INTEGER, 
    old_qty INTEGER, 
    new_qty INTEGER, 
    change_date DATE
);

CREATE OR REPLACE TRIGGER trg_inventory_audit
AFTER UPDATE OF product_inventory ON inventory
FOR EACH ROW
BEGIN
    INSERT INTO inventory_hist VALUES (:OLD.inventory_id, :OLD.product_inventory, :NEW.product_inventory, SYSDATE);
END;


-- Vista Materializada (Valor Inventario)
CREATE MATERIALIZED VIEW mv_inventory_value
REFRESH NEXT NEXT_DAY(TRUNC(SYSDATE), 'MONDAY')
AS
SELECT i.store_id, SUM(i.product_inventory * p.unit_price) AS total_value
FROM inventory i
JOIN products p ON i.product_id = p.product_id
GROUP BY i.store_id;


-- Función Valor de Orden
CREATE OR REPLACE FUNCTION fn_order_total(p_order_id IN INTEGER) RETURN NUMBER AS
    v_total NUMBER;
BEGIN
    SELECT SUM(quantity * unit_price) INTO v_total FROM order_items WHERE order_id = p_order_id;
    RETURN NVL(v_total, 0);
END;


-- Parámetros IN/OUT (Resumen Tienda)
CREATE OR REPLACE PROCEDURE sp_store_summary(
    p_store_id IN INTEGER, 
    p_order_count OUT INTEGER, 
    p_total_sales OUT NUMBER
) AS
BEGIN
    SELECT COUNT(order_id) INTO p_order_count FROM orders WHERE store_id = p_store_id;
    SELECT SUM(fn_order_total(order_id)) INTO p_total_sales FROM orders WHERE store_id = p_store_id;
END;



-- Inserción con Manejo de Excepciones
CREATE OR REPLACE PROCEDURE sp_add_customer(p_name IN VARCHAR2, p_email IN VARCHAR2) AS
BEGIN
    INSERT INTO customers (full_name, email_address) VALUES (p_name, p_email);
    COMMIT;
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        DBMS_OUTPUT.PUT_LINE('Error: El correo electrónico ya existe.');
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error inesperado.');
END;



-- Auditoría de Precios (Trigger)
CREATE TABLE price_audit (product_id INTEGER, old_price NUMBER, new_price NUMBER, change_date DATE);

CREATE OR REPLACE TRIGGER trg_price_audit
AFTER UPDATE OF unit_price ON products
FOR EACH ROW
BEGIN
    INSERT INTO price_audit VALUES (:OLD.product_id, :OLD.unit_price, :NEW.unit_price, SYSDATE);
END;




-- Calcular el valor total del inventario de la tienda
CREATE OR REPLACE PROCEDURE sp_inventario_total_tienda(p_store_id IN INTEGER) AS
    -- 1. Declaración del cursor con parámetros
    CURSOR cur_productos IS
        SELECT p.product_name, i.product_inventory, p.unit_price
        FROM inventory i
        JOIN products p ON i.product_id = p.product_id
        WHERE i.store_id = p_store_id;

    -- Variables para capturar los datos del cursor
    v_nombre_prod products.product_name%TYPE;
    v_cantidad    inventory.product_inventory%TYPE;
    v_precio      products.unit_price%TYPE;
    v_subtotal    NUMBER(12,2);
    v_total_acum  NUMBER(12,2) := 0;
BEGIN
    DBMS_OUTPUT.PUT_LINE('Inventario de la Tienda ID: ' || p_store_id);
    DBMS_OUTPUT.PUT_LINE('-------------------------------------------');

    -- 2. Abrir el cursor
    OPEN cur_productos;
    LOOP
        -- 3. Recuperar la fila actual en las variables
        FETCH cur_productos INTO v_nombre_prod, v_cantidad, v_precio;
        EXIT WHEN cur_productos%NOTFOUND; -- Condición de salida

        v_subtotal := v_cantidad * v_precio;
        v_total_acum := v_total_acum + v_subtotal;

        DBMS_OUTPUT.PUT_LINE('Producto: ' || v_nombre_prod || 
                             ' | Cant: ' || v_cantidad || 
                             ' | Subtotal: $' || v_subtotal);
    END LOOP;

    -- 4. Cerrar el cursor
    CLOSE cur_productos;

    DBMS_OUTPUT.PUT_LINE('-------------------------------------------');
    DBMS_OUTPUT.PUT_LINE('VALOR TOTAL DEL INVENTARIO: $' || v_total_acum);
END;
/




