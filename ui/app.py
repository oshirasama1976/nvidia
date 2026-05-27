"""M6: 動作確認用の薄い UI。API の /query を叩いて回答と参照を表示する。"""
import os

import gradio as gr
import httpx

API_URL = os.getenv("API_URL", "http://localhost:8001").rstrip("/")


def answer(question: str, history: list) -> str:
    resp = httpx.post(
        f"{API_URL}/query", json={"question": question}, timeout=120
    )
    resp.raise_for_status()
    data = resp.json()
    sources = "\n".join(
        f"[{i + 1}] {s['source']}" for i, s in enumerate(data["sources"])
    )
    return f"{data['answer']}\n\n---\n参照:\n{sources}"


demo = gr.ChatInterface(fn=answer, title="Nemotron RAG")

if __name__ == "__main__":
    demo.launch(server_name="0.0.0.0", server_port=7860)
