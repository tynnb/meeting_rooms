import psycopg
from psycopg.rows import dict_row

def connect():
    return psycopg.connect(row_factory=dict_row)

from uuid import uuid4

name="demo_"+uuid4().hex
with connect() as admin:
    admin.execute(f"CREATE TABLE {name}(room int, starts timestamp)")
    admin.commit()
    try:
        with connect() as a, connect() as b:
            # оба соединения видят, что помещение свободно
            for c in (a,b):
                assert not c.execute(f"SELECT * FROM {name} WHERE room=1").fetchall()
            # без ограничения обе вставки завершаются успешно
            for c in (a,b):
                c.execute(f"INSERT INTO {name} VALUES(1,current_date+time '12:00')")
                c.commit()
        print("Без ограничения:",admin.execute(f"SELECT count(*) AS n FROM {name}").fetchone())
    finally:
        admin.rollback()
        admin.execute(f"DROP TABLE {name}")