"""RAG オーケストレーション: 埋め込み -> 検索 -> リランク -> 生成。"""
from .config import settings
from .embeddings import EmbeddingsClient
from .llm import LLMClient
from .reranker import RerankerClient
from .vectorstore import VectorStore

SYSTEM_PROMPT = """あなたはドキュメントに基づいて回答するアシスタントです。
与えられたコンテキストの範囲内でのみ回答してください。
コンテキストに根拠が無い場合は「資料からは判断できません」と答えてください。
回答中で事実を述べる際は、根拠となるソースを [1] のように番号で示してください。"""


class RAGPipeline:
    def __init__(self) -> None:
        self.embeddings = EmbeddingsClient()
        self.store = VectorStore()
        self.reranker = RerankerClient()
        self.llm = LLMClient()

    async def query(self, question: str, top_k: int | None = None,
                    top_n: int | None = None) -> dict:
        top_k = top_k or settings.top_k
        top_n = top_n or settings.top_n

        qvec = await self.embeddings.embed_one(question)

        points = await self.store.search(qvec, top_k)
        chunks = [
            {
                "text": p.payload["text"],
                "source": p.payload["source"],
                "score": p.score,
            }
            for p in points
        ]

        if settings.use_reranker and chunks:
            ranked = await self.reranker.rerank(
                question, [c["text"] for c in chunks]
            )
            chunks = [
                {**chunks[r["index"]], "rerank_score": r["score"]}
                for r in ranked
            ]
        chunks = chunks[:top_n]

        context = "\n\n".join(
            f"[{i + 1}] (source: {c['source']})\n{c['text']}"
            for i, c in enumerate(chunks)
        )
        messages = [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": f"# コンテキスト\n{context}\n\n# 質問\n{question}"},
        ]

        answer = await self.llm.chat(messages)
        return {"answer": answer, "sources": chunks}
