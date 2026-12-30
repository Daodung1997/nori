# ============================================
# Stage 1: Build Rust Axum API Server (Release)
# ============================================
FROM rust:1-slim-bookworm AS builder
WORKDIR /app

# Keep peak LLVM/rustc memory strictly <= 900 MB within Render Free-tier Docker build RAM cap
ENV CARGO_BUILD_JOBS=1
ENV CARGO_NET_GIT_FETCH_WITH_CLI=true

COPY Cargo.toml Cargo.lock* ./
COPY crates ./crates
COPY migrations ./migrations
COPY migrations_postgres ./migrations_postgres
COPY src ./src

RUN cargo build --release --bin nori-api-server

# ============================================
# Stage 2: Minimal Debian Bookworm Slim Runtime
# ============================================
FROM debian:bookworm-slim AS runner
WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libheif-examples \
  && rm -rf /var/lib/apt/lists/* \
  && useradd -r -u 10001 -m nori \
  && mkdir -p /app/releases/android /app/releases/ios

ENV HOST=0.0.0.0
ENV PORT=8088
ENV NORI_DEMO_TODAY=LIVE
ENV RUST_LOG=nori_api_server=info,tower_http=info

COPY --from=builder /app/target/release/nori-api-server /app/nori-api-server
COPY releases ./releases
RUN chown -R nori:nori /app

USER nori
EXPOSE 8088

CMD ["/app/nori-api-server"]
