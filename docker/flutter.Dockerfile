FROM ghcr.io/cirruslabs/flutter:stable

USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
    libsqlite3-dev \
    sqlite3 \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

ENV PUB_CACHE=/pub-cache
RUN mkdir -p /pub-cache && chmod -R 777 /pub-cache

WORKDIR /workspace/app
