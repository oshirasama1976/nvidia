FROM python:3.11-slim
WORKDIR /srv
# CPU 版 torch を先に入れ、巨大な CUDA torch の取得を避ける
RUN pip install --no-cache-dir torch --index-url https://download.pytorch.org/whl/cpu
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py .
EXPOSE 80
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "80"]
