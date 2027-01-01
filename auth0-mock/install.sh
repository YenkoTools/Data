#!/usr/bin/bash

# Check if script is run as root
if [ "$EUID" -ne 0 ]; then
    echo "Error: This script must be run as root or with sudo"
    exit 1
fi

SERVICE_USER="auth0-mock"
INSTALL_DIR="/opt/auth0-mock"

# Optional: a certificate and key to replace the generated one
TLS_CERT="$1"
TLS_KEY="$2"

if [ "$#" -ne 0 ] && { [ "$#" -ne 2 ] || [ ! -f "$TLS_CERT" ] || [ ! -f "$TLS_KEY" ]; }; then
    echo "Usage: sudo $0 [<cert.pem> <key.pem>]"
    exit 1
fi

if id "$SERVICE_USER" &>/dev/null; then
    echo "User '$SERVICE_USER' already exists, continuing..."
else
    useradd -m -d "$INSTALL_DIR" -s /bin/bash "$SERVICE_USER"
    echo "User '$SERVICE_USER' created"
fi

# Add user to docker group for container access
usermod -aG docker "$SERVICE_USER"
echo "User '$SERVICE_USER' added to docker group"

loginctl enable-linger "$SERVICE_USER"

mkdir -p "$INSTALL_DIR"

cp -v auth0-mock.sh "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR/auth0-mock.sh"

cp -v auth0-mock.service /etc/systemd/system/

# Organizations and users to load at each start. A replaced seed file is kept as seed.yaml~
SEED_DIR="$INSTALL_DIR/.local/share/auth0-mock-data/seed"
for dir in "$INSTALL_DIR/.local" "$INSTALL_DIR/.local/share" "${SEED_DIR%/seed}" "$SEED_DIR"; do
    [ -d "$dir" ] || install -d -o "$SERVICE_USER" -g "$SERVICE_USER" "$dir"
done
if ! cmp -s seed/seed.yaml "$SEED_DIR/seed.yaml"; then
    install -v --backup=simple -o "$SERVICE_USER" -g "$SERVICE_USER" -m 644 seed/seed.yaml "$SEED_DIR/seed.yaml"
fi

if [ -n "$TLS_CERT" ]; then
    install -d -o "$SERVICE_USER" -g "$SERVICE_USER" -m 700 "$INSTALL_DIR/certs"
    install -v -o "$SERVICE_USER" -g "$SERVICE_USER" -m 644 "$TLS_CERT" "$INSTALL_DIR/certs/cert.pem"
    install -v -o "$SERVICE_USER" -g "$SERVICE_USER" -m 600 "$TLS_KEY" "$INSTALL_DIR/certs/key.pem"
fi

systemctl daemon-reexec
systemctl daemon-reload
systemctl enable auth0-mock.service

echo ""
echo "Installation complete!"
echo ""
echo "To start auth0-mock:"
echo "  sudo systemctl start auth0-mock.service"
echo ""
echo "To check status:"
echo "  sudo systemctl status auth0-mock.service"
echo ""
echo "To view logs:"
echo "  sudo journalctl -xeu auth0-mock.service"
echo ""
