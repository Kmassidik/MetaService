# Multi-stage: build the Swift parent inside the official Linux toolchain,
# then ship only the binary into a small runtime image.
# Build context = the MetaService repo root (control-plane + shared are referenced).
#
#   docker build -f docker/Dockerfile -t metaservice-root .
#
# Run (state and .env are mounted, never baked in):
#   docker run -d --name metaservice-root \
#     -p 127.0.0.1:9100:9100 \
#     -v metaservice-state:/state \
#     -v $PWD/secrets/.env:/etc/metaservice/.env:ro \
#     metaservice-root \
#     --db /state/root.sqlite3 --env-file /etc/metaservice/.env

FROM swift:6.2-noble AS build
RUN apt-get update && apt-get install -y --no-install-recommends libsqlite3-dev libssl-dev && rm -rf /var/lib/apt/lists/*
WORKDIR /build
COPY control-plane/arm64/Package.swift control-plane/arm64/Package.resolved ./
COPY shared/metaservice-shared ../shared/metaservice-shared
RUN swift package resolve
COPY control-plane/arm64/Sources ./Sources
COPY control-plane/arm64/Tests ./Tests
RUN swift build -c release --product metaservice-root -Xswiftc -static-stdlib

FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends libsqlite3-0 libcurl4 ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /build/.build/release/metaservice-root /usr/local/bin/metaservice-root
COPY control-plane/arm64/.env.example /etc/metaservice/.env.example
# State (SQLite DBs) and secrets are mounted at run time, never baked into the image.
VOLUME /state
EXPOSE 9100
ENTRYPOINT ["/usr/local/bin/metaservice-root", "--db", "/state/root.sqlite3", "--env-file", "/etc/metaservice/.env"]
