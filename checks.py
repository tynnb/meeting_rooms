from datetime import datetime, time, timedelta
from fastapi.testclient import TestClient
from api import app,connect
import psycopg

client=TestClient(app)

def call(url, payload=None, status=201, method="post"):
    response=client.request(method,url,json=payload)
    assert response.status_code==status,(url,response.text)
    return response.json()

def scalar(sql):
    with connect() as c:
        return next(iter(c.execute(sql).fetchone().values()))

assert scalar("SELECT current_user") == "cowork_app"
print("OK role cowork_app")
day=scalar("select current_date")+timedelta(days=12)
def at(h,m=0):
    return datetime.combine(day,time(h,m)).isoformat()

def state():
    return [scalar("select count(*) from "+t) for t in ("booking","payment","audit")]+[
            scalar("select balance from company where id=4")]

def cancel(k):
    return call("/cancel/"+str(k),status=200)["refund"]

for i in range(1,10):
    rows=call("/reports/"+str(i),status=200,method="get")
    if i==2:
        assert len(rows)==56 and rows[0]["load_pct"]==100 and rows[1]["load_pct"]==0
    if i==3:
        assert rows[0]["net"]==5800 and rows[1]["running"]==11600
    if i==1:
        assert [x["orders"] for x in rows]==[276,275,275,274] and rows[2]["rating"]==2
print("OK reports")

# Проверка создания, поиска, изменения и удаления записи справочника
url="/data/equipment"
k=call(url,{"name":"Тестовый экран"})["id"]
call(url,{"name":"Тестовый экран"},409)
call(url+"/"+str(k),{"name":"Тестовая камера"},200,"patch")
assert call(url+"?q=камера&sort=desc&limit=1",status=200,method="get")[0]["id"]==k
call(url+"/"+str(k),status=200,method="delete")
call(url+"/1",status=409,method="delete")
print("OK CRUD")

b=dict(room_id=4,desk_no=2,employee_id=5,tariff_id=2,participants=1,starts=at(10),ends=at(11))

base=state()
call("/bookings",dict(b,employee_id=1),409)
assert state()==base
call("/bookings",dict(b,desk_no=99),409)
assert state()==base
print("OK rollback")
# Разные сотрудники могут занять разные места, но не весь зал одновременно
k=call("/bookings",b)["id"]
assert state()[-1]==base[-1]-200
call("/bookings",dict(b,desk_no=3),409)
j=call("/bookings",dict(b,desk_no=3,employee_id=6))["id"]
hall=dict(b,desk_no=None,tariff_id=1,employee_id=7)
repair=dict(room_id=4,starts=at(10),ends=at(11),reason="Ремонт")
call("/bookings",hall,409)
call("/maintenance",repair,409)
refund1, refund2 = cancel(k), cancel(j)
assert refund1 == refund2 == 200
# Проверяем журнал именно той брони, которую только что отменили.
with connect() as db:
    change = db.execute("""SELECT before_row, after_row FROM audit
        WHERE entity='booking' AND action='UPDATE' AND after_row->>'id'=%s
        ORDER BY id DESC LIMIT 1""",(str(k),)).fetchone()
    assert change["before_row"]["cancelled"] is False
    assert change["after_row"]["cancelled"] is True
call("/cancel/"+str(k),status=409)
assert state()[-1]==base[-1]
r=call("/maintenance",repair)["id"]
call("/bookings",b,409)
cancel(r)
call("/bookings",dict(hall,participants=13),409)
call("/bookings",dict(b,tariff_id=1),409)
k=call("/bookings",hall)["id"]
# После аренды всего зала должны пройти 30 минут на уборку
call("/bookings",dict(b,starts=at(11,29),ends=at(12)),409)
j=call("/bookings",dict(b,starts=at(11,30),ends=at(12)))["id"]
cancel(j)
cancel(k)
print("OK hierarchy, service, cleanup, refund")
# У двух сотрудников одной компании общий дневной лимит
k=call("/bookings",dict(hall,employee_id=5,starts=at(8),ends=at(16)))["id"]
assert "лимит" in call("/bookings",dict(b,employee_id=8,starts=at(18),ends=at(19)),409)["detail"]
cancel(k)

items=call("/batch",[b,b,{}],200)
assert "error" in items[1] and "error" in items[2]
cancel(items[0]["id"])
assert state()[-1]==base[-1]
# DELETE с условием false ничего не удаляет, но всё равно проверяет право DELETE.
try:
    with connect() as c:
        c.execute("DELETE FROM booking WHERE false")
except psycopg.errors.InsufficientPrivilege:
    print("OK quota, batch, permissions")
else:
    raise AssertionError("role")

with connect() as db:
    with db.transaction(force_rollback=True):
        db.execute("UPDATE tariff SET per_hour=1250 WHERE id=1")
        record=db.execute("SELECT before_row,after_row FROM audit WHERE entity='tariff' ORDER BY id DESC LIMIT 1").fetchone()
        assert record["before_row"]["per_hour"]==1000 and record["after_row"]["per_hour"]==1250
        assert db.execute("SELECT count(*) AS n FROM audit WHERE entity='booking' AND action='UPDATE'").fetchone()["n"]>0
assert scalar("SELECT per_hour FROM tariff WHERE id=1")==1000
print("OK audit and manual rollback")