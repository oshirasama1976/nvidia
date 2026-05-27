"""TEI のリランクエンドポイント (/rerank) を叩くクライアント。"""
import httpx

from .config import settings


class RerankerClient:
    def __init__(self) -> None:
        self.url = settings.reranker_url.rstrip("/")

    async def rerank(self, query: str, texts: list[str]) -> list[dict]:
        async with httpx.AsyncClient(timeout=60) as client:
            resp = await client.post(
                f"{self.url}/rerank",
                json={"query": query, "texts": texts},
            )
            resp.raise_for_status()
            return resp.json()

    async def health(self) -> bool:
        try:
            async with httpx.AsyncClient(timeout=10) as client:
                resp = await client.get(f"{self.url}/health")
                return resp.status_code == 200
        except Exception:
            return False
