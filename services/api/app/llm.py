"""vLLM の OpenAI 互換エンドポイントを叩く薄いクライアント。"""
import httpx

from .config import settings


class LLMClient:
    def __init__(self) -> None:
        self.base_url = settings.vllm_base_url.rstrip("/")
        self.model = settings.vllm_model

    async def chat(self, messages: list[dict], temperature: float = 0.2,
                   max_tokens: int = 1024) -> str:
        async with httpx.AsyncClient(timeout=120) as client:
            resp = await client.post(
                f"{self.base_url}/chat/completions",
                json={
                    "model": self.model,
                    "messages": messages,
                    "temperature": temperature,
                    "max_tokens": max_tokens,
                },
            )
            resp.raise_for_status()
            return resp.json()["choices"][0]["message"]["content"]

    async def health(self) -> bool:
        try:
            async with httpx.AsyncClient(timeout=10) as client:
                resp = await client.get(f"{self.base_url}/models")
                return resp.status_code == 200
        except Exception:
            return False
