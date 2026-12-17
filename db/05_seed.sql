BEGIN;
-- историю добавляет владелец при развёртывании
INSERT INTO booking(room_id,desk_no,employee_id,tariff_id,participants,starts,ends,cancelled)
SELECT i%4+1,CASE WHEN i%4=3 THEN 1+day_no%12 END,
 5+(day_no+i)%26, CASE WHEN i%4=3 THEN 2 ELSE 1 END,
 CASE WHEN i%4=3 THEN 1 ELSE 2+day_no%3 END,
 a,a+interval '1 hour',false
FROM generate_series(1,151) day_no CROSS JOIN generate_series(0,7) i
CROSS JOIN LATERAL (SELECT current_date-day_no+make_time(8+i,0,0) a) q
ORDER BY day_no DESC,i;
UPDATE booking SET cancelled=true WHERE id%11=0; -- каждая 11-я запись отменена
UPDATE payment p SET paid_at=b.starts-CASE WHEN refund THEN interval '2 hours' ELSE interval '1 day' END
FROM booking b WHERE b.id=p.booking_id;
UPDATE tariff SET per_hour=1000 WHERE id=1;
SELECT reserve(1,NULL,NULL,NULL,NULL,current_date+1+time '09:00',current_date+1+time '11:00','Проверка проектора');
SELECT reserve(4,1,5,2,1,current_date+1+time '10:00',current_date+1+time '12:00');
COMMIT;
