FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc libc6-dev binutils libasound2-dev libdrm-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
