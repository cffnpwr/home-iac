# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

FROM golang:1.27.5-trixie@sha256:9e90ede802d84ae4c908cea5ebd9751386bd5c925d94e51c45b38844341e4e50 AS builder
WORKDIR /src

COPY --link go.mod go.sum ./

RUN --mount=type=cache,target=/go/pkg/mod go mod download

COPY --link cmd cmd
COPY --link internal internal

RUN --mount=type=cache,target=/go/pkg/mod \
  --mount=type=cache,target=/root/.cache/go-build \
  CGO_ENABLED=0 go build -trimpath -o /out/kea-ha-peers ./cmd/kea-ha-peers

FROM gcr.io/distroless/static-debian13:nonroot@sha256:18f4cc26c9ffa7f20a359298be7deadac5c607c8e03a02b8119f1a5fc2f82c99

LABEL org.opencontainers.image.source=https://github.com/cffnpwr/home-iac

COPY --from=builder --link /out/kea-ha-peers /usr/local/bin/kea-ha-peers

ENTRYPOINT ["/usr/local/bin/kea-ha-peers"]
