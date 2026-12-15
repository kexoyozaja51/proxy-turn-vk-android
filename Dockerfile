FROM golang:1.26-alpine AS builder

WORKDIR /app

COPY go.mod go.sum ./
RUN go mod download

COPY server/ ./server/

RUN CGO_ENABLED=0 go build \
    -trimpath \
    -ldflags="-s -w" \
    -o /wdtt-server ./server

FROM alpine:latest

RUN apk add --no-cache \
    ca-certificates \
    iptables \
    nftables \
    wireguard-tools \
    iproute2

WORKDIR /app

COPY --from=builder /wdtt-server /usr/local/bin/wdtt-server

ENV CONFIG_DIR=/data
ENV LISTEN_ADDR=0.0.0.0:56000
ENV LISTEN_RAW_ADDR=0.0.0.0:56003

EXPOSE 56000/udp
EXPOSE 56003/udp

COPY --chmod=755 <<'START' /usr/local/bin/start-qwdtt
#!/bin/sh
set -eu

# Kill Switch
nft -f - <<'RULES'
add table inet qwdtt_guard
delete table inet qwdtt_guard

table inet qwdtt_guard {
    chain forward {
        type filter hook forward priority -10; policy accept;

        iifname { "wdtt0", "wdttraw0" } oifname != "wdtt-sb-tun" counter drop
    }

    chain input {
        type filter hook input priority -10; policy accept;

        iifname { "wdtt0", "wdttraw0" } counter drop
    }
}
RULES

exec wdtt-server \
    -config-dir "$CONFIG_DIR" \
    -listen "$LISTEN_ADDR" \
    -listen-raw "$LISTEN_RAW_ADDR" \
    -password "${MAIN_PASSWORD:-}" \
    -admin "${ADMIN_TG_ID:-}" \
    -bot-token "${BOT_TOKEN:-}"
START

CMD ["/usr/local/bin/start-qwdtt"]