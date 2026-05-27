"""bge-reranker をローカルで動かす小さなリランカサービス。
TEI の /rerank と同じ HTTP 契約を提供するので、api 側は無改修で差し替え可能。
"""
import os
from contextlib import asynccontextmanager

from fastapi import FastAPI
from pydantic import BaseModel
from sentence_transformers import CrossEncoder

MODEL_ID = os.getenv("RERANKER_MODEL", "BAAI/bge-reranker-v2-m3")
MAX_LENGTH = int(os.getenv("RERANKER_MAX_LENGTH", "512"))

_state: dict = {}


@asynccontextmanager
async def lifespan(app: FastAPI):
    # 起動時にモデルをロード (CPU)。完了するまでサービスは応答しない。
    _state["model"] = CrossEncoder(MODEL_ID, max_length=MAX_LENGTH, device="cpu")
    yield
    _state.clear()


app = FastAPI(title="reranker", lifespan=lifespan)


class RerankRequest(BaseModel):
    query: str
    texts: list[str]


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}


@app.post("/rerank")
def rerank(req: RerankRequest) -> list[dict]:
    """TEI 互換: [{"index": int, "score": float}, ...] をスコア降順で返す。"""
    if not req.texts:
        return []
    pairs = [(req.query, t) for t in req.texts]
    scores = _state["model"].predict(pairs)
    ranked = sorted(
        ({"index": i, "score": float(s)} for i, s in enumerate(scores)),
        key=lambda x: x["score"],
        reverse=True,
    )
    return ranked
