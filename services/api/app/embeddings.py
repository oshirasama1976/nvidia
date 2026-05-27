"""TEI (Text Embeddings Inference) の埋め込みクライアント。"""
import httpx

from .config import settings


class EmbeddingsClient:
    def __init__(self) -> None:
        self.url = settings.embeddings_url.rstrip("/")

    async def embed(self, texts: list[str]) -> list[list[float]]:
        async with httpx.AsyncClient(timeout=60) as client:
            resp = await client.post(f"{self.url}/embed", json={"inputs": texts})
            resp.raise_for_status()
            return resp.json()

    async def embed_one(self, text: str) -> list[float]:
        return (await self.embed([text]))[0]

    async def health(self) -> bool:
        try:
            async with httpx.AsyncClient(timeout=10) as client:
                resp = await client.get(f"{self.url}/health")
                return resp.status_code == 200
        except Exception:
            return False
