CREATE VIEW calendar AS
SELECT
    b.*,
    r.name AS room_name,
    e.name AS employee_name,
    e.company_id
FROM booking b
JOIN room r ON b.room_id = r.id
LEFT JOIN employee e ON e.id = b.employee_id
WHERE NOT b.cancelled;

CREATE VIEW inventory AS
SELECT
    r.id,
    r.name,
    r.capacity,
    r.cleanup,
    f.level_no,
    b.address,
    string_agg(q.name, ', ' ORDER BY q.name) AS equipment
FROM room r
JOIN floor f ON f.id = r.floor_id
JOIN building b ON b.id = f.building_id
LEFT JOIN room_equipment x ON x.room_id = r.id
LEFT JOIN equipment q ON q.id = x.equipment_id
GROUP BY r.id, f.level_no, b.address;

CREATE MATERIALIZED VIEW daily AS
SELECT
    paid_at::date AS day,
    SUM(value) AS net
FROM payment
GROUP BY 1;

CREATE FUNCTION refresh_daily()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW daily;
END;
$$;

\getenv pass APP_PASSWORD

CREATE ROLE cowork_app LOGIN PASSWORD :'pass';

REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;

GRANT EXECUTE ON FUNCTION reserve, cancel_slot, refresh_daily
TO cowork_app;

GRANT SELECT ON ALL TABLES IN SCHEMA public TO cowork_app;

-- При создании компании баланс устанавливается по DEFAULT
-- Изменять баланс напрямую приложение не должно
GRANT INSERT (name), UPDATE (name), DELETE
ON company TO cowork_app;

GRANT INSERT (name, email, company_id), DELETE
ON employee TO cowork_app;

GRANT INSERT (name, manager_id, floor_id, capacity), DELETE
ON room TO cowork_app;

GRANT INSERT (name, per_hour, for_desk), DELETE
ON tariff TO cowork_app;

GRANT INSERT (name), DELETE
ON equipment TO cowork_app;

-- Не разрешаем менять компанию сотрудника, тк это исказит принадлежность старых бронирований и платежей
GRANT UPDATE (name, email) ON employee TO cowork_app;

GRANT UPDATE (name, cleanup) ON room TO cowork_app;

GRANT UPDATE (name, per_hour) ON tariff TO cowork_app;

GRANT UPDATE (name) ON equipment TO cowork_app;

GRANT USAGE ON SEQUENCE
    company_id_seq,
    employee_id_seq,
    room_id_seq,
    tariff_id_seq,
    equipment_id_seq
TO cowork_app;