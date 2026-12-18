from concurrent.futures import ThreadPoolExecutor
from threading import Barrier, BrokenBarrierError
from api import connect
import psycopg

def race(level, quota=False):
    barrier=Barrier(2,timeout=10)

    with connect() as db:
        day = db.execute("""SELECT current_date+i AS d FROM generate_series(21,90) i
            WHERE NOT EXISTS (SELECT FROM calendar WHERE starts::date=current_date+i
            AND (room_id IN (1,2) OR company_id IN (SELECT company_id FROM employee WHERE id IN (5,6))))
            ORDER BY i LIMIT 1""").fetchone()
    if not day:
        raise RuntimeError("Нет свободной даты для проверки")
    date = day["d"]

    def attempt(i):
        try:
            with connect() as db:
                db.execute("SET TRANSACTION ISOLATION LEVEL "+level)
                db.execute("SET LOCAL lock_timeout='8s'")
                room,person,hours=(1+i,5+3*i,5) if quota else (2,5+i,1)
                assert not db.execute("""SELECT 1 FROM calendar WHERE room_id=%s
                    AND starts::date=%s""",(room,date)).fetchall()
                # Оба потока уже увидели свободный ресурс до попытки записи
                barrier.wait()
                k=db.execute("""SELECT reserve(%s,NULL,%s,1,2,%s::date+time '09:00',
                    %s::date+time '09:00'+%s*interval '1 hour') AS id""",
                    (room,person,date,date,hours)).fetchone()["id"]
            return k
        except BrokenBarrierError as exc:
            raise RuntimeError("Два подключения не дошли до барьера за 10 секунд") from exc
        except psycopg.Error as error:

            if error.sqlstate not in ("23P01","40P01","40001","P0001"):
                raise
            if error.sqlstate=="P0001" and "лимит" not in str(error):
                raise
            return error.sqlstate

    with ThreadPoolExecutor(2) as pool:
        result=list(pool.map(attempt,range(2)))
    print(level,"quota" if quota else "room",result)
    # Успех возвращает id брони, отказ — SQLSTATE
    ids=[k for k in result if isinstance(k,int)]
    with connect() as db:
        count=db.execute("SELECT count(*) AS n FROM calendar WHERE starts::date=%s AND room_id IN (1,2)",(date,)).fetchone()["n"]

        for k in ids:
            db.execute("SELECT cancel_slot(%s)",(k,))
    assert len(ids)==count==1

for level in ("READ COMMITTED","SERIALIZABLE"):
    race(level)
    race(level,True)