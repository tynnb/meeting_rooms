from datetime import datetime
from pathlib import Path
from typing import Literal

import psycopg
from psycopg.rows import dict_row
from fastapi import FastAPI, HTTPException, Query
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field

app = FastAPI(title="Коворкинг • консоль оператора", version="1.0")
report_path = Path(__file__).with_name("reports.sql")

# Запросы для отчётов хранятся отдельно, номер отчёта задаёт порядок в файле.
try:
    reports = [
        s for s in report_path.read_text(encoding="utf-8").split(";")
        if s.strip()
    ]
except OSError as exc:
    raise RuntimeError(f"Не удалось прочитать отчёты из {report_path}") from exc

# Первый список полей используется при добавлении записи, второй — при изменении.
# Имена таблиц и столбцов в динамический SQL подставляем только из этого словаря.
fields = {
    "company": ("name", "name"),
    "employee": ("name email company_id", "name email"),
    "room": ("name manager_id floor_id capacity", "name cleanup"),
    "tariff": ("name per_hour for_desk", "name per_hour"),
    "equipment": ("name", "name"),
}
catalogs = list(fields)
readable = catalogs + ["booking", "payment", "inventory", "audit", "building", "floor"]


def connect():
    # Адрес БД и пароль psycopg получает из переменных окружения контейнера.
    # dict_row нужен, чтобы возвращать результат запроса с именами столбцов.
    return psycopg.connect(user="cowork_app", row_factory=dict_row)


def message(ex):
    return {
        "23P01": "Занято помещение, место или сотрудник",
        "23505": "Запись уже существует",
        "23503": "Ошибка связи с другой записью",
        "P0002": "Объект не найден",
        "40001": "Повторите транзакцию",
        "40P01": "Повторите транзакцию",
    }.get(
        ex.sqlstate,
        ex.diag.message_primary if ex.sqlstate == "P0001" else "Ошибка данных или соединения",
    )


@app.exception_handler(psycopg.Error)
async def db_error(request, ex):
    # Ошибки ограничений БД возвращаем клиенту как конфликт или неверные данные.
    # При ошибке сериализации клиенту надо заново выполнить всю операцию.
    code = ex.sqlstate or ""
    status = 409 if code in (
        "23P01", "23505", "23503", "40001", "40P01", "P0001"
    ) else (
        422 if code.startswith(("22", "23", "P0", "42")) else 503
    )
    return JSONResponse({"detail": message(ex), "code": code}, status_code=status)


class Slot(BaseModel):
    model_config = ConfigDict(extra="forbid")
    room_id: int = Field(gt=0)
    starts: datetime
    ends: datetime


class Order(Slot):
    desk_no: int | None = Field(default=None, gt=0)
    employee_id: int = Field(gt=0)
    tariff_id: int = Field(gt=0)
    participants: int = Field(gt=0)


class Repair(Slot):
    reason: str = Field(min_length=1, max_length=200)


def create_slot(c, s):
    if s.starts.tzinfo or s.ends.tzinfo:
        raise HTTPException(422, "Введите местное время без смещения")

    # Для ремонта передаём NULL вместо реквизитов арендатора.
    # Проверку интервалов, лимитов и списание денег выполняет сама БД.
    info = (
        (s.desk_no, s.employee_id, s.tariff_id, s.participants)
        if isinstance(s, Order) else (None,) * 4
    )
    return c.execute(
        "SELECT reserve(%s,%s,%s,%s,%s,%s,%s,%s) AS id",
        (s.room_id, *info, s.starts, s.ends, getattr(s, "reason", None)),
    ).fetchone()


@app.post("/bookings", status_code=201)
def book(order: Order):
    # При выходе из with соединение фиксирует транзакцию, а при исключении
    # откатывает её. Бронь и списание поэтому не сохраняются по отдельности.
    with connect() as c:
        return create_slot(c, order)


@app.post("/maintenance", status_code=201)
def maintenance(repair: Repair):
    with connect() as c:
        return create_slot(c, repair)


@app.post("/cancel/{key}")
def cancel(key: int):
    with connect() as c:
        return c.execute(
            "SELECT cancel_slot(%s) AS refund", (key,)
        ).fetchone()


@app.post("/batch")
def batch(rows: list[dict]):
    """Независимая обработка строк массива JSON с точками сохранения."""
    from pydantic import ValidationError

    result = []
    with connect() as c, c.transaction():
        for i, row in enumerate(rows, 1):
            try:
                # Вложенная транзакция создаёт SAVEPOINT: откат одной заявки
                # не затрагивает остальные принятые заявки из массива.
                with c.transaction():
                    item = create_slot(c, Order(**row))
            except (ValidationError, HTTPException):
                item = {"error": "Проверьте поля и формат времени"}
            except psycopg.Error as ex:
                # При сбое соединения или всей транзакции продолжать нельзя.
                if not ex.sqlstate or ex.sqlstate.startswith(("40", "08")):
                    raise
                item = {"error": message(ex)}
            result.append({"row": i, **item})
    return result


@app.get("/reports/{number}")
def report(number: int):
    if not 1 <= number <= len(reports):
        raise HTTPException(404)

    with connect() as c:
        # Перед отчётом по платежам обновляем материализованное представление.
        if number == 3:
            c.execute("SELECT refresh_daily()")
        return c.execute(reports[number - 1]).fetchall()


@app.get("/data/{table}")
def listing(
    table: str,
    q: str = "",
    sort: Literal["asc", "desc"] = "asc",
    limit: int = Query(30, ge=1, le=100),
    offset: int = Query(0, ge=0),
):
    if table not in readable:
        raise HTTPException(404)

    # Поиск идёт по текстовому представлению строки, limit и offset задают страницу.
    # Имена таблиц проверены, направление сортировки ограничено типом Literal.
    with connect() as c:
        return c.execute(
            f"SELECT * FROM {table} x WHERE x::text ILIKE %s ORDER BY id {sort} LIMIT %s OFFSET %s",
            ("%" + q + "%", limit, offset),
        ).fetchall()


def change(table, values, key=None):
    if table not in catalogs:
        raise HTTPException(404)

    insert_fields, update_fields = fields[table]
    allowed = set((insert_fields if key is None else update_fields).split())

    # INSERT требует полный набор полей, PATCH может менять только часть.
    if not values or not values.keys() <= allowed or (
        key is None and values.keys() != allowed
    ):
        raise HTTPException(422, "Поля: " + ", ".join(sorted(allowed)))

    for k, v in values.items():
        kind = (
            str if k in ("name", "email") else bool if k == "for_desk"
            else (int, float) if k == "per_hour" else int
        )
        if (
            not isinstance(v, kind)
            or (type(v) == bool and kind != bool)
            or (kind == str and not v.strip())
        ):
            raise HTTPException(422, "Неверный тип или пустое поле " + k)

    # Значения пользователя передаём параметрами, а не вставляем в текст SQL.
    params = list(values.values())
    if key is None:
        sql = f"INSERT INTO {table} ({','.join(values)}) VALUES ({','.join(['%s'] * len(values))})"
    else:
        sql = f"UPDATE {table} SET " + ",".join(k + "=%s" for k in values) + " WHERE id=%s"
        params.append(key)

    with connect() as c:
        row = c.execute(sql + " RETURNING *", params).fetchone()
        if not row:
            raise HTTPException(404)
        return row


@app.post("/data/{table}", status_code=201)
def add(table: str, values: dict):
    return change(table, values)


@app.patch("/data/{table}/{key}")
def edit(table: str, key: int, values: dict):
    return change(table, values, key)


@app.delete("/data/{table}/{key}")
def remove(table: str, key: int):
    if table not in catalogs:
        raise HTTPException(404)

    with connect() as c:
        if not c.execute(f"DELETE FROM {table} WHERE id=%s", (key,)).rowcount:
            raise HTTPException(404)
        return {"deleted": key}
