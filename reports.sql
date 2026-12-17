-- 1. Популярность залов по числу заявок, включая пустые залы
WITH totals AS (
 SELECT r.id,r.name,count(c.id) AS orders FROM room r
 LEFT JOIN calendar c ON c.room_id=r.id AND c.service IS NULL GROUP BY r.id
)
SELECT *,rank() OVER(ORDER BY orders DESC) AS rating FROM totals ORDER BY rating,id;
-- 2. Загрузка вчера по часам в место-минутах, зал целиком занимает всю ёмкость
WITH hours AS (
 SELECT generate_series(current_date-1+time '08:00',current_date-1+time '21:00',interval '1 hour') AS h
), usage AS (
 SELECT r.id,r.capacity,h,sum(extract(epoch FROM least(c.ends,h+interval '1 hour')-greatest(c.starts,h))
 /60 * CASE WHEN c.desk_no IS NULL THEN r.capacity ELSE 1 END)
 FILTER(WHERE c.id IS NOT NULL) AS minutes
 FROM room r CROSS JOIN hours LEFT JOIN calendar c ON c.room_id=r.id AND c.service IS NULL
 AND c.starts<h+interval '1 hour' AND c.ends>h GROUP BY r.id,h
)
SELECT id,h,round(100*coalesce(minutes,0)/(60*capacity),2) AS load_pct FROM usage ORDER BY id,h;
-- 3. Движение средств по дням с учётом возвратов
SELECT day,net,sum(net) OVER(ORDER BY day) AS running,
 net-lag(net) OVER(ORDER BY day) AS growth FROM daily ORDER BY day;
-- 4. Часовые окна на завтра для аренды зала целиком
WITH slots AS (
 SELECT generate_series(current_date+1+time '08:00',current_date+1+time '21:00',interval '1 hour') AS a
)
SELECT r.id,r.name,a FROM room r CROSS JOIN slots WHERE NOT EXISTS(
 SELECT 1 FROM calendar c WHERE c.room_id=r.id AND c.blocked_until>a
 AND c.starts<a+interval '1 hour'+r.cleanup*interval '1 minute') ORDER BY a,r.id;
-- 5. Компании с повторными отменами
SELECT x.name,count(*) AS cancellations,sum(amount) AS returned FROM company x
JOIN employee e ON e.company_id=x.id JOIN booking b ON b.employee_id=e.id
WHERE cancelled GROUP BY x.id HAVING count(*)>=2 ORDER BY returned DESC;
-- 6. Ближайшие работы и ответственные
SELECT c.starts,c.ends,c.service,c.room_name,e.email FROM calendar c
JOIN room r ON r.id=c.room_id JOIN employee e ON e.id=r.manager_id
WHERE c.service IS NOT NULL AND c.ends>localtimestamp ORDER BY c.starts;
-- 7. Два наиболее активных организатора каждой компании
WITH people AS (
 SELECT company_id,employee_id,employee_name,count(*) AS orders FROM calendar
 WHERE employee_id IS NOT NULL GROUP BY company_id,employee_id,employee_name
), positions AS (
 SELECT *,row_number() OVER(PARTITION BY company_id ORDER BY orders DESC,employee_id) AS pos FROM people
)
SELECT * FROM positions WHERE pos<=2 ORDER BY company_id,pos;
-- 8. Остаток общего лимита на завтра
SELECT x.id,x.name,x.daily_minutes-coalesce(sum(extract(epoch FROM c.ends-c.starts)/60),0) AS remaining
FROM company x LEFT JOIN calendar c ON c.company_id=x.id AND c.starts::date=current_date+1
GROUP BY x.id ORDER BY x.id;
-- 9. Прогноз числа свободных залов по часам по четырём таким же дням недели
WITH sample AS (
 SELECT i,h,current_date+1-7*i+make_time(h,0,0) AS a
 FROM generate_series(1,4) i CROSS JOIN generate_series(8,21) h
), free AS (
 SELECT i,h,count(r.id) FILTER(WHERE NOT EXISTS(
 SELECT FROM calendar c WHERE c.room_id=r.id AND c.blocked_until>a
 AND c.starts<a+interval '1 hour'+r.cleanup*interval '1 minute')) AS rooms
 FROM sample CROSS JOIN room r GROUP BY i,h
)
SELECT h,round(avg(rooms),2) AS expected_free FROM free GROUP BY h ORDER BY h;
