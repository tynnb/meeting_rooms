CREATE FUNCTION check_slot() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r room; t tariff; c company; used numeric; duration numeric;
BEGIN
 SELECT * INTO STRICT r FROM room WHERE id=NEW.room_id FOR SHARE;
 NEW.blocked_until:=NEW.ends;
 NEW.amount:=0;
 IF NEW.service IS NOT NULL THEN RETURN NEW; END IF;
 IF NEW.participants>r.capacity OR (NEW.desk_no IS NOT NULL AND NEW.participants<>1) THEN
   RAISE EXCEPTION 'Недопустимое число участников';
 END IF;
 IF NEW.desk_no IS NULL THEN
   NEW.blocked_until:=NEW.ends+r.cleanup*interval '1 minute'; -- время на уборку
 END IF;
 SELECT * INTO STRICT t FROM tariff WHERE id=NEW.tariff_id FOR SHARE;
 IF t.for_desk<>(NEW.desk_no IS NOT NULL) THEN RAISE EXCEPTION 'Другой тип тарифа'; END IF;
 duration:=extract(epoch FROM NEW.ends-NEW.starts)/60;
 IF duration<15 OR duration<>trunc(duration) THEN RAISE EXCEPTION 'Минимум 15 минут, целое число минут'; END IF;
 NEW.amount:=round(duration*t.per_hour/60,2);
 -- блокировка компании для проверки общего дневного лимита
 SELECT x.* INTO STRICT c FROM company x JOIN employee e ON e.company_id=x.id
 WHERE e.id=NEW.employee_id FOR UPDATE OF x;
 SELECT coalesce(sum(extract(epoch FROM b.ends-b.starts)/60),0) INTO used
 FROM booking b JOIN employee e ON e.id=b.employee_id
 WHERE e.company_id=c.id AND NOT b.cancelled AND b.starts>=NEW.starts::date
 AND b.starts<NEW.starts::date+1;
 IF used+duration>c.daily_minutes THEN RAISE EXCEPTION 'Исчерпан дневной лимит компании'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER validate_slot BEFORE INSERT ON booking FOR EACH ROW EXECUTE FUNCTION check_slot();

CREATE FUNCTION settle() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE delta numeric;
BEGIN
 IF NEW.service IS NOT NULL THEN RETURN NULL; END IF;
 delta:=CASE WHEN NEW.cancelled THEN -NEW.amount ELSE NEW.amount END; -- при отмене возвращаем сумму
 UPDATE company SET balance=balance-delta WHERE id=(SELECT company_id FROM employee WHERE id=NEW.employee_id)
 AND balance>=delta;
 IF NOT FOUND THEN RAISE EXCEPTION 'Недостаточно средств'; END IF;
 INSERT INTO payment(booking_id,value,refund) VALUES(NEW.id,delta,NEW.cancelled);
 RETURN NULL;
END $$;
CREATE TRIGGER payment_event AFTER INSERT OR UPDATE OF cancelled ON booking
 FOR EACH ROW EXECUTE FUNCTION settle();

CREATE FUNCTION reserve(r int,d int,e int,t int,n int,a timestamp,z timestamp,reason text DEFAULT NULL)
RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE k int;
BEGIN
 IF a<=clock_timestamp()::timestamp THEN RAISE EXCEPTION 'Начало должно быть в будущем'; END IF;
 INSERT INTO booking(room_id,desk_no,employee_id,tariff_id,participants,starts,ends,service)
 VALUES(r,d,e,t,n,a,z,reason) RETURNING id INTO k;
 RETURN k;
END $$;
CREATE FUNCTION cancel_slot(k int) RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v numeric;
BEGIN
 UPDATE booking SET cancelled=true WHERE id=k AND NOT cancelled AND starts>clock_timestamp()::timestamp
 RETURNING amount INTO v;
 IF NOT FOUND THEN RAISE EXCEPTION 'Запись отсутствует, отменена или уже началась'; END IF;
 RETURN v;
END $$;
CREATE INDEX booking_start ON booking(starts);
CREATE INDEX booking_person ON booking(employee_id,starts DESC);
CREATE INDEX payment_date ON payment(paid_at);
