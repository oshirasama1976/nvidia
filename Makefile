.PHONY: up up-ui down logs ingest eval health ps

# コアスタックを起動 (vllm + embeddings + reranker + qdrant + api)
up:
	docker compose up -d --build

# UI 付きで起動
up-ui:
	docker compose --profile ui up -d --build

# 全停止 (tools / ui プロファイル含む)
down:
	docker compose --profile ui --profile tools down

# api のログを追う
logs:
	docker compose logs -f api

# M3: tools/data/ の文書を取り込む (再実行しても重複しない)
ingest:
	docker compose --profile tools run --rm --build ingest

# M6: 検索評価 (hit_rate / MRR)
eval:
	docker compose --profile tools run --rm --build eval

# 各依存サービスの疎通確認
health:
	curl -s http://localhost:8001/health | python3 -m json.tool

ps:
	docker compose ps
