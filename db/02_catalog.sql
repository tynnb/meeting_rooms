INSERT INTO building(address) VALUES ('пр. Минина'),('ул. Азина'),('ш. Красноармейское');
INSERT INTO floor(building_id,level_no) VALUES(1,2),(2,1),(3,3),(1,4);
INSERT INTO company(name,balance) VALUES ('Оператор',0),('Вектор',5000000),('Маяк',5000000),('Контур',5000000);
INSERT INTO employee(company_id,name,email)
SELECT CASE WHEN i<=4 THEN 1 ELSE 2+i%3 END,
 (ARRAY['Ирина','Вера','Анна','Ольга','Мария','Елена'])[(i-1)%6+1]||' '||
 (ARRAY['Смирнова','Орлова','Ершова','Соколова','Петрова'])[(i-1)/6+1],
 'member'||i||'@example.org' FROM generate_series(1,30) i; -- 30 сотрудников, первые 4 управляют комнатами
INSERT INTO room(floor_id,manager_id,name,capacity) VALUES
(1,1,'Конференц-зал пр. Минина',9),(2,2,'Бизнес-переговорка ул. Азина',5),
(3,3,'Малый переговорный зал ш. Красноармейское',4),(4,4,'Студия',12);
INSERT INTO desk SELECT 4,i FROM generate_series(1,12) i; -- 12 мест в студии
INSERT INTO equipment(name) VALUES ('проектор'),('экран'),('система видеоконференций'),
('интерактивная доска'),('телевизор'),('флипчарт'),('монитор');
INSERT INTO room_equipment VALUES(1,1),(1,2),(1,3),(2,4),(2,5),(3,6),(3,7),(4,7);
INSERT INTO tariff(name,per_hour,for_desk) VALUES ('Переговорная',900,false),('Место',200,true);
