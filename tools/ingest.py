"""M3: 取り込みパイプライン。
data/ 配下の .txt / .md を チャンク分割 -> 埋め込み -> Qdrant へ upsert する。
ポイント ID を内容から決めるため、再実行しても重複しない (冪等)。
"""
import glob
import os
import uuid

import httpx
from qdrant_client import QdrantClient, models

EMBEDDINGS_URL = os.getenv("EMBEDDINGS_URL", "http://localhost:8080").rstrip("/")
QDRANT_URL = os.getenv("QDRANT_URL", "http://localhost:6333")
COLLECTION = os.getenv("QDRANT_COLLECTION", "docs")
EMBEDDING_DIM = int(os.getenv("EMBEDDING_DIM", "1024"))
DATA_DIR = os.getenv("DATA_DIR", "./data")
CHUNK_SIZE = int(os.getenv("CHUNK_SIZE", "800"))
CHUNK_OVERLAP = int(os.getenv("CHUNK_OVERLAP", "120"))
BATCH = int(os.getenv("EMBED_BATCH", "32"))

# 冪等な ID 生成用の固定 namespace
NAMESPACE = uuid.UUID("12345678-1234-5678-1234-567812345678")


def chunk_text(text: str, size: int, overlap: int) -> list[str]:
    text = text.strip()
    chunks, start = [], 0
    while start < len(text):
        chunks.append(text[start:start + size])
        start += size - overlap
    return [c for c in chunks if c.strip()]


def embed(texts: list[str]) -> list[list[float]]:
    out: list[list[float]] = []
    with httpx.Client(timeout=120) as client:
        for i in range(0, len(texts), BATCH):
            resp = client.post(
                f"{EMBEDDINGS_URL}/embed", json={"inputs": texts[i:i + BATCH]}
            )
            resp.raise_for_status()
            out.extend(resp.json())
    return out


def main() -> None:
    client = QdrantClient(url=QDRANT_URL)
    if not client.collection_exists(COLLECTION):
        client.create_collection(
            collection_name=COLLECTION,
            vectors_config=models.VectorParams(
                size=EMBEDDING_DIM, distance=models.Distance.COSINE
            ),
        )
        print(f"created collection: {COLLECTION}")

    files = sorted(
        glob.glob(os.path.join(DATA_DIR, "**/*.txt"), recursive=True)
        + glob.glob(os.path.join(DATA_DIR, "**/*.md"), recursive=True)
    )
    if not files:
        raise SystemExit(f"no .txt/.md files under {DATA_DIR}")

    points: list[models.PointStruct] = []
    for path in files:
        with open(path, encoding="utf-8") as f:
            chunks = chunk_text(f.read(), CHUNK_SIZE, CHUNK_OVERLAP)
        source = os.path.relpath(path, DATA_DIR)
        vectors = embed(chunks)
        for i, (chunk, vec) in enumerate(zip(chunks, vectors)):
            pid = str(uuid.uuid5(NAMESPACE, f"{source}:{i}"))
            points.append(
                models.PointStruct(
                    id=pid,
                    vector=vec,
                    payload={"text": chunk, "source": source, "chunk_index": i},
                )
            )
        print(f"  {source}: {len(chunks)} chunks")

    client.upsert(collection_name=COLLECTION, points=points)
    print(f"upserted {len(points)} points (re-run safe / idempotent)")


if __name__ == "__main__":
    main()
