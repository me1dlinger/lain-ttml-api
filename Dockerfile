# Runtime image only: it copies an already compiled binary.
#
# The binaries are compiled by the workflow on a runner of their own
# architecture (`dart compile exe`, the same SDK the tests use) and handed to
# this build as build/lain_ttml_api-<arch>:
#
#   dart pub get
#   dart compile exe bin/lain_ttml_api.dart -o build/lain_ttml_api-amd64
#   docker build --platform linux/amd64 .
#
# Keeping compilation out of the image build means no Dart SDK is needed here
# and nothing has to be compiled under QEMU for the arm64 image.
#
# The base is Debian rather than Alpine: a compiled executable links against
# glibc, which musl cannot load.
FROM debian:bookworm-slim

# Buildx sets this to the target architecture (`amd64` / `arm64`), which picks
# the matching binary; a local build defaults to the host's architecture.
ARG TARGETARCH=amd64

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates unzip libsqlite3-0 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY build/lain_ttml_api-${TARGETARCH} /app/lain_ttml_api
COPY data/ /app/bundle/
COPY docs/ /app/docs/

RUN chmod +x /app/lain_ttml_api \
    && mkdir -p /app/data

ENV PORT=8383
ENV BUNDLED_INDEX=/app/bundle/amll-index.json.gz
ENV DATA_DIR=/app/data
ENV AMLL_RAW_BASE=https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main
ENV INDEX_URL=https://github.com/me1dlinger/lain-ttml-api/releases/latest/download/amll-index.json.gz
ENV RATE_LIMIT_PER_MINUTE=120
ENV API_KEY=admin@ttml
ENV CONFIG_FILE=/app/config.conf

EXPOSE 8383

VOLUME ["/app/data"]

ENTRYPOINT ["/app/lain_ttml_api"]
