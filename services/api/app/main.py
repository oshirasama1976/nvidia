"""FastAPI エントリポイント。/health と /query を公開する。"""
from fastapi import FastAPI
from pydantic import BaseModel

from .embeddings import EmbeddingsClient
from .llm import LLMClient
from .rag import RAGPipeline
from .reranker import RerankerClient
from .vectorstore import VectorStore

app = FastAPI(title="Nemotron RAG API")
pipeline = RAGPipeline()


class QueryRequest(BaseModel):
    question: str
    top_k: int | None = None
    top_n: int | None = None


@app.get("/health")
async def health() -> dict:
    return {
        "embeddings": await EmbeddingsClient().health(),
        "reranker": await RerankerClient().health(),
        "vectorstore": await VectorStore().health(),
        "llm": await LLMClient().health(),
    }


@app.post("/query")
async def query(req: QueryRequest) -> dict:
    return await pipeline.query(req.question, req.top_k, req.top_n)
