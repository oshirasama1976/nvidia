"""M6: 検索の評価ハーネス。
qa.jsonl の各質問を API に投げ、expected_source が検索結果に入ったかで
hit_rate と MRR を測る。
"""
import json
import os

import httpx

API_URL = os.getenv("API_URL", "http://localhost:8001").rstrip("/")
QA_FILE = os.getenv("QA_FILE", "./qa.example.jsonl")


def load_qa(path: str) -> list[dict]:
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def main() -> None:
    qa = load_qa(QA_FILE)
    hits, rr_sum = 0, 0.0

    with httpx.Client(timeout=120) as client:
        for item in qa:
            resp = client.post(
                f"{API_URL}/query", json={"question": item["question"]}
            )
            resp.raise_for_status()
            sources = [s["source"] for s in resp.json()["sources"]]
            expected = item["expected_source"]

            if expected in sources:
                hits += 1
                rank = sources.index(expected) + 1
                rr_sum += 1.0 / rank
                mark = f"OK   (rank {rank})"
            else:
                mark = "MISS"
            print(f"  {mark:14} | {item['question'][:48]}")

    n = len(qa) or 1
    print(f"\nhit_rate = {hits}/{len(qa)} = {hits / n:.3f}")
    print(f"MRR      = {rr_sum / n:.3f}")


if __name__ == "__main__":
    main()
