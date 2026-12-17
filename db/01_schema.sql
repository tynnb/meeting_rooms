CREATE EXTENSION btree_gist; -- for diapason intersections etc, смотри exclude
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
CREATE TABLE building(id serial PRIMARY KEY, address text UNIQUE NOT NULL);
CREATE TABLE floor(id serial PRIMARY KEY, building_id int NOT NULL REFERENCES building,
 level_no int NOT NULL, UNIQUE(building_id,level_no));
CREATE TABLE company(id serial PRIMARY KEY, name text NOT NULL UNIQUE CHECK(trim(name)<>''),
 balance numeric(14,2) NOT NULL DEFAULT 0 CHECK(balance>=0),
 daily_minutes int NOT NULL DEFAULT 480 CHECK(daily_minutes>0));
CREATE TABLE employee(id serial PRIMARY KEY, company_id int NOT NULL REFERENCES company,
 name text NOT NULL CHECK(trim(name)<>''), email text NOT NULL UNIQUE CHECK(email ~ '^[^ @]+@[^ @]+[.][^ @]+$'));
CREATE TABLE room(id serial PRIMARY KEY, floor_id int NOT NULL REFERENCES floor,
 manager_id int NOT NULL UNIQUE REFERENCES employee, name text UNIQUE NOT NULL CHECK(trim(name)<>''),
 capacity int NOT NULL CHECK(capacity BETWEEN 1 AND 100));
CREATE TABLE desk(room_id int REFERENCES room ON DELETE CASCADE, num int CHECK(num>0),
 PRIMARY KEY(room_id,num));
CREATE TABLE equipment(id serial PRIMARY KEY, name text NOT NULL UNIQUE CHECK(trim(name)<>''));
CREATE TABLE room_equipment(room_id int REFERENCES room ON DELETE CASCADE,
 equipment_id int REFERENCES equipment, PRIMARY KEY(room_id,equipment_id));
CREATE TABLE tariff(id serial PRIMARY KEY,name text NOT NULL UNIQUE CHECK(trim(name)<>''),
 per_hour numeric(9,2) NOT NULL CHECK(per_hour>0), for_desk boolean NOT NULL);
CREATE TABLE booking(
 id serial PRIMARY KEY, room_id int NOT NULL REFERENCES room, desk_no int,
 FOREIGN KEY(room_id,desk_no) REFERENCES desk,
 employee_id int REFERENCES employee, tariff_id int REFERENCES tariff,
 participants int, service text, starts timestamp NOT NULL, ends timestamp NOT NULL,
 blocked_until timestamp NOT NULL, amount numeric(12,2) NOT NULL CHECK(amount>=0),
 cancelled boolean NOT NULL DEFAULT false,
 CHECK((service IS NULL AND employee_id IS NOT NULL AND tariff_id IS NOT NULL
       AND participants IS NOT NULL AND participants>0)
    OR (service IS NOT NULL AND trim(service)<>'' AND employee_id IS NULL
       AND tariff_id IS NULL AND participants IS NULL AND desk_no IS NULL)),
 CHECK(starts<ends AND starts::date=ends::date AND starts::time>='08:00' -- :: - privedenie tipa
       AND ends::time<='22:00' AND blocked_until>=ends),
 CONSTRAINT occupied EXCLUDE USING gist( -- int4range - diapason; exclude - ne udovl vsem odnovr
 room_id WITH =, (int4range(desk_no,desk_no,'[]')) WITH &&, -- overlap
 (tsrange(starts,blocked_until)) WITH &&) WHERE (NOT cancelled),
 CONSTRAINT busy_employee EXCLUDE USING gist(employee_id WITH =,
 (tsrange(starts,ends)) WITH &&) WHERE (NOT cancelled AND employee_id IS NOT NULL)
);
CREATE TABLE payment(id serial PRIMARY KEY, booking_id int NOT NULL REFERENCES booking,
 paid_at timestamp NOT NULL DEFAULT localtimestamp, value numeric(12,2) NOT NULL CHECK(value<>0),
 refund boolean NOT NULL, UNIQUE(booking_id,refund), CHECK(refund=(value<0)));
CREATE TABLE audit(id bigserial PRIMARY KEY, entity text, action text, happened timestamptz DEFAULT now(),
 actor text DEFAULT session_user, before_row jsonb, after_row jsonb);
CREATE FUNCTION log_change() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$ -- for audit
BEGIN
 INSERT INTO audit(entity,action,before_row,after_row) VALUES(TG_TABLE_NAME,TG_OP,to_jsonb(OLD),to_jsonb(NEW));
 RETURN NULL;
END $$;
CREATE TRIGGER booking_log AFTER INSERT OR UPDATE OR DELETE ON booking FOR EACH ROW EXECUTE FUNCTION log_change();
CREATE TRIGGER tariff_log AFTER INSERT OR UPDATE OR DELETE ON tariff FOR EACH ROW EXECUTE FUNCTION log_change();
