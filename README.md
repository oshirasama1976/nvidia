# nemotron-rag

NVIDIA Nemotron + vLLM の上に構築した、セルフホスト型の RAG（Retrieval-Augmented Generation）スタック。外部の LLM API・SaaS ベクトル DB に依存せず、`docker compose` だけで **生成・埋め込み・リランク・ベクトル検索** を完結させる。

## 概要

社内ドキュメントなど外に出せないデータを扱う RAG では、生成も検索もすべて自前環境で完結させたい場面がある。本リポジトリは、すでに稼働している Nemotron + vLLM（OpenAI 互換 API）を生成エンジンとして、その上に検索スタックを積み上げ、`docker compose` 一発で立ち上がる構成にまとめたもの。

- 完全セルフホスト（生成・埋め込み・リランク・ベクトル DB すべてローカル）
- `docker compose up` で再現可能。healthcheck により起動順序を保証
- リランク導入の効果を、評価コーパスで定量化（下記「評価結果」）

## アーキテクチャ

リクエストは API を起点に「クエリ埋め込み → ベクトル検索 → リランク → 生成」と流れる。

| サービス | 役割 | 実装 |
|---|---|---|
| vLLM（外部） | 生成 | 既存の Nemotron + vLLM に OpenAI 互換 API で接続 |
| `embeddings` | 埋め込み | Text Embeddings Inference + `BAAI/bge-m3` |
| `reranker` | リランク | 自前 FastAPI サービス + `bge-reranker-v2-m3`（cross-encoder） |
| `qdrant` | ベクトル DB | Qdrant |
| `api` | オーケストレーション | FastAPI。検索〜リランク〜生成を束ねる |
| `ui` | 動作確認 | Gradio |

生成エンジンの vLLM はあえて compose の外に置き、API 経由で接続する設計にしている。すでに別管理で動いている vLLM をそのまま再利用でき、生成と検索の責務・ライフサイクルを分離できる。

## 評価結果

リランク導入の効果を、Docker / Docker Compose をテーマにした 18 文書・22 問の評価コーパスで測定した。指標は recall@5（正解文書が上位 5 件に入った割合）と MRR。

| 構成 | recall@5 | MRR |
|---|---|---|
| Dense 検索のみ | 0.864 (19/22) | 0.652 |
| Dense + リランク | **1.000 (22/22)** | **0.773** |

dense 検索が取りこぼした 3 問は、いずれも「ボリューム」という、文書同士が最も近接したクラスタに集中していた。bi-encoder による埋め込み検索は、互いに似た文書をベクトル空間で団子状にまとめ、正解文書を上位から押し出す。cross-encoder のリランカは、クエリと候補文書をペアのまま評価することでこの取り違えを解消し、3 問すべてを上位 5 件に回収した。

## クイックスタート

前提: Docker / Docker Compose、NVIDIA Container Toolkit、稼働中の vLLM（OpenAI 互換 API、ホストの `:8000`）。

```bash
cp .env.example .env
# .env の VLLM_MODEL を、稼働中の vLLM が返すモデル ID に設定する
#   curl -s localhost:8000/v1/models で確認できる

make up                # embeddings / reranker / qdrant / api を起動
bash setup-corpus.sh   # 評価用コーパスと qa セットを生成
make ingest            # コーパスを取り込み
make eval              # 検索評価 (recall@5 / MRR)
make up-ui             # http://localhost:7860 で動作確認 UI
```

文書を追加するには `tools/data/` に `.txt` / `.md` を置いて `make ingest`。取り込みは冪等で、再実行しても重複しない。

## リポジトリ構成

```
nemotron-rag/
├── docker-compose.yml      # 全サービス定義（healthcheck / restart ポリシー込み）
├── .env.example            # 設定テンプレート
├── Makefile                # up / ingest / eval などのショートカット
├── setup-corpus.sh         # 評価コーパス + qa セットの生成スクリプト
├── services/api/           # オーケストレーション API (FastAPI)
│   └── app/                # config / llm / embeddings / reranker / vectorstore / rag / main
├── reranker/               # 自前リランカサービス (FastAPI + cross-encoder)
├── tools/                  # 取り込み (ingest.py) と評価 (eval.py)
└── ui/                     # 動作確認用 Gradio UI
```

## 設計上の判断

- **vLLM を外部接続に** — 生成エンジンは compose の外。既存の vLLM 資産を再利用し、生成と検索を疎結合に保つ。API は `host.docker.internal` 経由でホストの vLLM に到達する。
- **リランカは自前サービス** — 既製の Text Embeddings Inference の CPU リランカが当該環境でセグフォルト（SIGSEGV）したため、`sentence-transformers` の cross-encoder を載せた自前 FastAPI サービスに置き換えた。TEI と同一の `/rerank` HTTP 契約を保ったので、API 側は無改修で差し替えられた。
- **起動順序を healthcheck で保証** — `depends_on` は「コンテナ起動」までしか待たない。各サービスに healthcheck を定義し `condition: service_healthy` で依存させることで、モデルロード完了前のリクエストによる起動レースを排除した。
- **取り込みの冪等性** — チャンク ID を内容（ファイル名 + チャンク位置）から決定するため、同じ文書を何度取り込んでも重複しない。

## 評価コーパスについて

`setup-corpus.sh` が、Docker / Docker Compose をテーマにした 16 文書（4 クラスタ）と 22 問の評価セットを生成する。各クラスタ内をあえて近接した話題で構成し、検索が「似ているが答えではない文書」を区別する必要があるよう設計してある。クローン後に `setup-corpus.sh` → `make ingest` → `make eval` で評価を再現できる。
