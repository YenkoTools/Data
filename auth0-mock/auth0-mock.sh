#!/bin/bash

CONTAINER_NAME="auth0-mock"
IMAGE="docker.io/sergiught/auth0-mock:0.237.0"
BIND_ADDRESS="127.0.0.1"   # anyone who can reach the mock can mint tokens; keep it on loopback
PORT_HTTP=8080
PORT_HTTPS=8443
ISSUER_URL="https://localhost:${PORT_HTTPS}/"
DEFAULT_AUDIENCE="https://localhost:${PORT_HTTPS}/api/v2/"
MGMT_STORE="true"          # true: the Management API remembers created objects until restart
LOGIN_PAGE="true"          # true: /authorize shows a login form instead of signing in at once
TLS_CERT_DIR="$HOME/certs" # cert.pem and key.pem here replace the generated certificate
DATA_PATH="$HOME/.local/share/auth0-mock-data"

start_container() {
    echo "Starting auth0-mock container..."

    # Remove existing container if present
    docker rm -f $CONTAINER_NAME 2>/dev/null || true

    mkdir -p "$DATA_PATH/tls" "$DATA_PATH/seed"

    # Keep one signing key so issued tokens stay valid across restarts
    if [ ! -s "$DATA_PATH/signing-key.pem" ]; then
        (umask 077; openssl genrsa -out "$DATA_PATH/signing-key.pem" 2048) || return 1
    fi

    local extra_args=()
    if [ -f "$TLS_CERT_DIR/cert.pem" ] && [ -f "$TLS_CERT_DIR/key.pem" ]; then
        extra_args+=(-v "$TLS_CERT_DIR:/certs:ro"
            -e TLS_CERT_FILE=/certs/cert.pem
            -e TLS_KEY_FILE=/certs/key.pem)
    elif [ -e "$TLS_CERT_DIR/cert.pem" ] || [ -e "$TLS_CERT_DIR/key.pem" ]; then
        echo "Error: $TLS_CERT_DIR needs both cert.pem and key.pem"
        return 1
    fi

    if [ -f "$DATA_PATH/seed/seed.yaml" ]; then
        extra_args+=(-e SEED_FILE=/seed/seed.yaml)
    fi

    # --user lets the container read the key files, which only the service user can.
    # ADMIN_ALLOW_REMOTE is required to listen inside the container
    docker run -d \
        --name $CONTAINER_NAME \
        --restart=unless-stopped \
        --user "$(id -u):$(id -g)" \
        -p ${BIND_ADDRESS}:${PORT_HTTP}:8080 \
        -p ${BIND_ADDRESS}:${PORT_HTTPS}:8443 \
        -e ADMIN_ALLOW_REMOTE=true \
        -e "ISSUER_URL=$ISSUER_URL" \
        -e "DEFAULT_AUDIENCE=$DEFAULT_AUDIENCE" \
        -e "MGMT_STORE=$MGMT_STORE" \
        -e "LOGIN_PAGE=$LOGIN_PAGE" \
        -e TLS_CACHE_DIR=/data/tls \
        -e SIGNING_KEY_FILE=/data/signing-key.pem \
        -v "$DATA_PATH/tls:/data/tls" \
        -v "$DATA_PATH/signing-key.pem:/data/signing-key.pem:ro" \
        -v "$DATA_PATH/seed:/seed:ro" \
        "${extra_args[@]}" \
        --health-cmd "wget -qO- http://127.0.0.1:8080/healthz || exit 1" \
        --health-interval 30s \
        --health-timeout 5s \
        --health-retries 3 \
        --health-start-period 10s \
        "$IMAGE" || return 1

    echo "auth0-mock container started successfully."
}

stop_container() {
    echo "Stopping auth0-mock container..."
    docker stop "$CONTAINER_NAME" 2>/dev/null || echo "Container is not running."
    docker rm "$CONTAINER_NAME" 2>/dev/null || echo "Container already removed."
}

status_container() {
    docker ps -a --filter "name=$CONTAINER_NAME"
}

check_health() {
    echo "Checking auth0-mock container health..."

    if ! docker ps --format "{{.Names}}" | grep -q "^${CONTAINER_NAME}$"; then
        echo "Container is not running"
        return 1
    fi

    if ! curl -sf --max-time 5 "http://127.0.0.1:${PORT_HTTP}/healthz" >/dev/null 2>&1; then
        echo "auth0-mock is not responding"
        return 1
    fi

    echo "auth0-mock is healthy and accessible at http://localhost:${PORT_HTTP} and https://localhost:${PORT_HTTPS}"
    return 0
}

case "$1" in
    start) start_container ;;
    stop) stop_container ;;
    status) status_container ;;
    health) check_health ;;
    *) echo "Usage: $0 {start|stop|status|health}" ;;
esac
