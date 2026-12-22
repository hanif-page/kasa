FROM rust:1.89-slim-bookworm AS builder

WORKDIR /app

# Cache dependencies first using a temporary manifest + stub sources
COPY Cargo.toml Cargo.lock* ./
RUN mkdir -p src && printf 'fn main() {}\n' > src/main.rs && printf '' > src/lib.rs \
    && cargo build --release \
    && rm -rf src

# Build actual application and embedded migrations
COPY migrations ./migrations
COPY src ./src
RUN touch src/main.rs src/lib.rs && cargo build --release

FROM debian:bookworm-slim AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin kasa

COPY --from=builder /app/target/release/kasa_backend /usr/local/bin/kasa_backend

USER kasa
EXPOSE 8080

ENV BIND_ADDR=0.0.0.0:8080
ENV APP_ENV=production
ENV DEV_AUTH_BYPASS=false

ENTRYPOINT ["/usr/local/bin/kasa_backend"]
