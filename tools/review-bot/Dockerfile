# どこでも同じ箱で動かす。Cloud Run・自分のサーバー・Docker のどれでもこのまま使う。
FROM python:3.13-slim

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /code
COPY pyproject.toml uv.lock README.md /code/
COPY src /code/src
RUN uv pip install --system ".[gcp]"

RUN useradd --create-home bot && mkdir -p /data && chown bot /data
USER bot
ENV REVIEW_BOT_HOST=0.0.0.0 \
    REVIEW_BOT_DATA_DIR=/data \
    PORT=8080
EXPOSE 8080
ENTRYPOINT ["review-bot"]
CMD ["serve"]
