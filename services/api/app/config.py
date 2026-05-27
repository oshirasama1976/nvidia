"""環境変数からの設定。compose の environment で上書きされる。"""
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    vllm_base_url: str = "http://vllm:8000/v1"
    vllm_model: str = "CHANGE_ME"
    embeddings_url: str = "http://embeddings:80"
    reranker_url: str = "http://reranker:80"
    qdrant_url: str = "http://qdrant:6333"
    qdrant_collection: str = "docs"
    embedding_dim: int = 1024
    top_k: int = 20
    top_n: int = 5
    use_reranker: bool = True


settings = Settings()
