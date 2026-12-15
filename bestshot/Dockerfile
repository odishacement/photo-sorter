FROM python:3.12-slim
RUN pip install --no-cache-dir pillow pillow-heif numpy
COPY bestshot.py /app/bestshot.py
ENTRYPOINT ["python", "/app/bestshot.py"]
