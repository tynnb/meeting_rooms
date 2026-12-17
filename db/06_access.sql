CREATE VIEW calendar AS SELECT b.*,r.name room_name,e.name employee_name,e.company_id
FROM booking b JOIN room r ON b.room_id=r.id LEFT JOIN employee e ON e.id=b.employee_id
WHERE NOT b.cancelled;
CREATE VIEW inventory AS SELECT r.id,r.name,r.capacity,r.cleanup,f.level_no,b.address,
 string_agg(q.name,', ' ORDER BY q.name) equipment FROM room r JOIN floor f ON f.id=r.floor_id
 JOIN building b ON b.id=f.building_id LEFT JOIN room_equipment x ON x.room_id=r.id
 LEFT JOIN equipment q ON q.id=x.equipment_id GROUP BY r.id,f.level_no,b.address;
CREATE MATERIALIZED VIEW daily AS SELECT paid_at::date AS day,sum(value) net FROM payment GROUP BY 1;
CREATE FUNCTION refresh_daily() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN REFRESH MATERIALIZED VIEW daily; END $$;
