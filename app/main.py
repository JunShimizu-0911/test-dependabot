"""ECS 上で動かす最小の FastAPI アプリ。"""

from fastapi import FastAPI

app = FastAPI()


@app.get("/")
def hello() -> dict[str, str]:
    """ブラウザーからの動作確認用。"""
    return {"message": "Hello, World!"}


@app.get("/health")
def health() -> dict[str, str]:
    """ALB がコンテナの稼働を確認するための URL。"""
    return {"status": "ok"}
