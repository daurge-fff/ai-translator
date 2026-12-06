# ── Build stage ──────────────────────────────────────────────────────────────
FROM rust:1-slim AS builder

RUN apt-get update \
    && apt-get install -y --no-install-recommends pkg-config ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

# Copy the manifests first so the dependency compilation layer is cached even
# when only application code changes.
COPY Cargo.toml Cargo.lock ./
RUN mkdir -p src \
    && echo 'fn main() {}' > src/main.rs \
    && cargo build --release \
    && rm -rf target/release/deps/contextual_translator_api* \
              target/release/contextual-translator-api

COPY src ./src
COPY tests ./tests
RUN cargo build --release

# ── Runtime stage ────────────────────────────────────────────────────────────
FROM debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --create-home app

WORKDIR /app
COPY --from=builder /build/target/release/contextual-translator-api /usr/local/bin/api

USER app
ENV PORT=3214 RUST_LOG=info
EXPOSE 3214

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD curl -fsS "http://127.0.0.1:${PORT}/health" || exit 1

ENTRYPOINT ["/usr/local/bin/api"]
