"""Qdrant ベクトルストアの薄いラッパ。"""
from qdrant_client import AsyncQdrantClient, models

from .config import settings


class VectorStore:
    def __init__(self) -> None:
        self.client = AsyncQdrantClient(url=settings.qdrant_url)
        self.collection = settings.qdrant_collection

    async def ensure_collection(self, dim: int) -> None:
        if not await self.client.collection_exists(self.collection):
            await self.client.create_collection(
                collection_name=self.collection,
                vectors_config=models.VectorParams(
                    size=dim, distance=models.Distance.COSINE
                ),
            )

    async def search(self, vector: list[float], top_k: int):
        res = await self.client.query_points(
            collection_name=self.collection,
            query=vector,
            limit=top_k,
            with_payload=True,
        )
        return res.points

    async def health(self) -> bool:
        try:
            await self.client.get_collections()
            return True
        except Exception:
            return False
