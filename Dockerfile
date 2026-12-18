FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chmod=644 *.py *.sql ./

USER 1000

CMD ["uvicorn", "api:app", "--host", "0.0.0.0"]