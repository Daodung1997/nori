# ============================================
# Stage 1: Build Rust Axum API Server (Release)
# ============================================
FROM rust:1.85-slim AS builder
WORKDIR /app

COPY Cargo.toml Cargo.lock* ./
COPY migrations ./migrations
COPY src ./src

RUN cargo build --release

# ============================================
# Stage 2: Minimal Debian Slim Runtime
# ============================================
FROM debian:bookworm-slim AS runner
WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates \
  && rm -rf /var/lib/apt/lists/* \
  && mkdir -p /app/data

ENV PORT=8088
ENV DATABASE_URL=sqlite:/app/data/nori.db?mode=rwc
ENV NORI_DEMO_TODAY=2026-12-07
ENV RUST_LOG=info

COPY --from=builder /app/target/release/nori-api-server /app/nori-api-server

EXPOSE 8088

CMD ["/app/nori-api-server"]
