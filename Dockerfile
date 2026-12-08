FROM python:3.12-slim

# Python の出力をすぐ CloudWatch Logs に流す。
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt \
    && useradd --create-home appuser

COPY app/ ./app/
USER appuser
EXPOSE 8000

# Fargate/ALB から接続できるよう、全インターフェースで待ち受ける。
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
