# Auth0 Mock

A local stand-in for Auth0 ([sergiught/auth0-mock](https://github.com/sergiught/auth0-mock)). It issues signed tokens, serves JWKS and OpenID discovery, and imitates the Management API, so you can develop and test without an Auth0 tenant.

## Table of Contents

1. [Overview](#overview)
2. [Prerequisites](#prerequisites)
3. [Files](#files)
4. [Installation](#installation)
5. [Managing the Service](#managing-the-service)
6. [Management Script Commands](#management-script-commands)
7. [Connecting to Auth0 Mock](#connecting-to-auth0-mock)
8. [Usage Examples](#usage-examples)
9. [Configuration](#configuration)
10. [Running Without systemd](#running-without-systemd)
11. [Data Persistence and Backups](#data-persistence-and-backups)
12. [Health Checks](#health-checks)
13. [Troubleshooting](#troubleshooting)
14. [Security Notes](#security-notes)
15. [Uninstall](#uninstall)
16. [Additional Resources](#additional-resources)

---

## Overview

| Property | Value |
|----------|-------|
| Container image | `docker.io/sergiught/auth0-mock:0.237.0` |
| Container name | `auth0-mock` |
| Service user | `auth0-mock` |
| systemd unit | `auth0-mock.service` |
| Network mode | bridge, ports published on `127.0.0.1` |
| HTTPS endpoint | `https://localhost:8443` |
| HTTP endpoint | `http://localhost:8080` |
| Data path | `/opt/auth0-mock/.local/share/auth0-mock-data` |
| Upstream | <https://sergiu.dev/auth0-mock/> |

---

## Prerequisites

- Docker installed and running
- Root or sudo access
- `openssl` on the host
- Ports 8080 and 8443 free on the host

---

## Files

| File | Purpose | Installed to |
|------|---------|--------------|
| `auth0-mock.sh` | Container management script (`start`, `stop`, `status`, `health`) | `/opt/auth0-mock/auth0-mock.sh` |
| `auth0-mock.service` | systemd unit file | `/etc/systemd/system/auth0-mock.service` |
| `install.sh` | Installation script (requires root); optionally installs a certificate | Not installed |
| `uninstall.sh` | Removes the service, user, and data (requires root) | Not installed |
| `README.md` | This document | Not installed |

---

## Installation

1. Run the install script from this directory:

   ```bash
   cd /path/to/Data/auth0-mock
   sudo ./install.sh
   ```

   To serve a certificate that your machine already trusts, such as one from [mkcert](https://github.com/FiloSottile/mkcert) that covers `localhost`, pass it in:

   ```bash
   sudo ./install.sh /path/to/localhost.pem /path/to/localhost-key.pem
   ```

2. Start the service for the first time:

   ```bash
   sudo systemctl start auth0-mock.service
   ```

3. Confirm it is healthy:

   ```bash
   sudo -u auth0-mock /opt/auth0-mock/auth0-mock.sh health
   ```

**What `install.sh` does:**

1. Creates the `auth0-mock` system user with home directory `/opt/auth0-mock`
2. Adds `auth0-mock` to the `docker` group
3. Enables user lingering (`loginctl enable-linger auth0-mock`)
4. Copies `auth0-mock.sh` to `/opt/auth0-mock/` and makes it executable
5. Copies `auth0-mock.service` to `/etc/systemd/system/`
6. If you pass a certificate and key, copies them to `/opt/auth0-mock/certs/`
7. Reloads systemd and enables the service to start on boot

---

## Managing the Service

```bash
# Start
sudo systemctl start auth0-mock.service

# Stop
sudo systemctl stop auth0-mock.service

# Check status
sudo systemctl status auth0-mock.service

# Enable auto-start on boot (done by install.sh)
sudo systemctl enable auth0-mock.service

# Disable auto-start
sudo systemctl disable auth0-mock.service

# View logs
sudo journalctl -xeu auth0-mock.service

# Follow logs in real time
sudo journalctl -fu auth0-mock.service
```

---

## Management Script Commands

Run the management script directly as the service user:

```bash
sudo -u auth0-mock /opt/auth0-mock/auth0-mock.sh <command>
```

| Command | Action |
|---------|--------|
| `start` | Removes any existing `auth0-mock` container and starts a new one |
| `stop` | Stops and removes the container |
| `status` | Shows the container's state (`docker ps -a`) |
| `health` | Checks that the container is running and `/healthz` responds |

---

## Connecting to Auth0 Mock

| Field | Value |
|-------|-------|
| Domain | `localhost:8443` |
| Issuer | `https://localhost:8443/` |
| Default audience | `https://localhost:8443/api/v2/` |
| Client ID | any value, for example `demo` |
| Client secret | any value |

| Endpoint | Path |
|----------|------|
| Token | `POST /oauth/token` |
| JWKS | `/.well-known/jwks.json` |
| OpenID discovery | `/.well-known/openid-configuration` |
| Management API | `/api/v2/` |
| Web UI | `/` |

Auth0 SDKs expect HTTPS. Without your own certificate, the mock generates a self-signed one and keeps it in `/opt/auth0-mock/.local/share/auth0-mock-data/tls`, so your client must be told to trust it.

---

## Usage Examples

### Request a token

```bash
curl -k -X POST https://localhost:8443/oauth/token \
  -d 'grant_type=client_credentials&client_id=demo&client_secret=x&audience=https://my-api.example.com'
```

Drop `-k` if the mock uses a certificate your machine trusts.

### Seed organizations and users

`auth0-mock/seed/seed.yaml` lists the organizations, users, and memberships to load at every start. Edit it, re-run `install.sh`, then restart the service.

Both ends of a membership must be in the file. One bad entry under `management` stops all of it from loading. Check the result with `docker logs auth0-mock 2>&1 | grep seed`.

### Stub a Management API response

Add to `auth0-mock/seed/seed.yaml`:

```yaml
expectations:
  - method: GET
    path: /api/v2/users/auth0|seed
    override: true
    response:
      status: 200
      body:
        user_id: auth0|seed
```

The [built-in management store](https://sergiu.dev/auth0-mock/guides/stored-data/) is on (`MGMT_STORE`), so a stub for a stored path such as users or roles needs `override: true`. Without it, the store answers instead of the stub.

Once a client is created through the Management API, `/oauth/token` requires that client's `client_secret`.

Re-run `install.sh` and restart the service to load it. See the [seed file guide](https://sergiu.dev/auth0-mock/guides/seed-file/) for claims, permissions, and MFA settings.

---

## Configuration

Settings are variables at the top of `auth0-mock.sh`. Edit the installed copy (or edit here and re-run `install.sh`), then restart the service.

| Variable | Default | Purpose |
|----------|---------|---------|
| `BIND_ADDRESS` | `127.0.0.1` | Host address for both ports. Read [Security Notes](#security-notes) before changing it |
| `PORT_HTTP` | `8080` | Host port for HTTP |
| `PORT_HTTPS` | `8443` | Host port for HTTPS |
| `ISSUER_URL` | `https://localhost:8443/` | `iss` claim and discovery base URL |
| `DEFAULT_AUDIENCE` | `https://localhost:8443/api/v2/` | `aud` claim when a request names none |
| `MGMT_STORE` | `true` | `true` makes the Management API remember created objects until restart |
| `LOGIN_PAGE` | `true` | `true` makes a logged-out `/authorize` show a [login form](https://sergiu.dev/auth0-mock/reference/configuration/) instead of signing in at once |
| `TLS_CERT_DIR` | `$HOME/certs` | Directory holding your `cert.pem` and `key.pem` (`/opt/auth0-mock/certs` for the service) |

---

## Running Without systemd

```bash
docker run --rm -p 127.0.0.1:8080:8080 -p 127.0.0.1:8443:8443 \
  -e ADMIN_ALLOW_REMOTE=true \
  docker.io/sergiught/auth0-mock:0.237.0
```

---

## Data Persistence and Backups

`/opt/auth0-mock/.local/share/auth0-mock-data` holds:

| Path | Contents |
|------|----------|
| `signing-key.pem` | Token signing key, so tokens stay valid across restarts |
| `tls/` | Generated certificate |
| `seed/seed.yaml` | Organizations and users loaded at start, installed from `auth0-mock/seed/seed.yaml` |

Objects created through the Management API are held in memory and are lost on restart. Add the ones you want to keep to the [seed file](#seed-organizations-and-users).

**Back up:**

```bash
sudo tar -czf auth0-mock-backup.tar.gz -C /opt/auth0-mock/.local/share auth0-mock-data
```

**Restore:**

```bash
sudo systemctl stop auth0-mock.service
sudo tar -xzf auth0-mock-backup.tar.gz -C /opt/auth0-mock/.local/share
sudo systemctl start auth0-mock.service
```

---

## Health Checks

```bash
# Check service status
sudo systemctl status auth0-mock.service

# Run the built-in health check
sudo -u auth0-mock /opt/auth0-mock/auth0-mock.sh health

# Check the container's own health status
docker inspect --format '{{.State.Health.Status}}' auth0-mock

# Test the endpoint directly
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/healthz

# View container logs
docker logs auth0-mock
```

Expected:

- The built-in check prints `auth0-mock is healthy and accessible at` followed by both URLs.
- The container reports `healthy`.
- `curl` prints `200`.

---

## Troubleshooting

### Certificate errors from a client

**Cause:** The client does not trust the generated certificate.

**Fix:** Re-run `install.sh` with a certificate your machine trusts, then restart the service.

### On Linux, `curl` works but the browser says the site is not secure

**Cause:** Browsers can keep their own certificate store. `mkcert -install` does not reach all of them, including LibreWolf profiles under `~/.config/librewolf` and Flatpak browsers.

**Fix:** Add the mkcert CA to the browser's store with `certutil` (package `libnss3-tools` on Debian and Ubuntu).

1. Find the certificate stores. Each result's directory is one store:

   ```bash
   find ~/.config/librewolf ~/.librewolf ~/.var/app -name cert9.db 2>/dev/null
   ```

2. Add the CA to the store your browser uses, replacing `/path/to/store` with that directory:

   ```bash
   certutil -A -d sql:/path/to/store -t "C,," -n "mkcert development CA" \
     -i "$(mkcert -CAROOT)/rootCA.pem"
   ```

3. Quit the browser completely, then reopen it.

This makes the browser trust every certificate your mkcert CA signs. To undo it:

```bash
certutil -D -d sql:/path/to/store -n "mkcert development CA"
```

### Log warns that `/admin0` can be reached from other machines

**Cause:** The mock listens on all addresses inside the container. It cannot see that Docker publishes the ports on `127.0.0.1` only.

**Fix:** None needed while `BIND_ADDRESS` is `127.0.0.1`.

### A token is rejected because of its issuer or audience

**Cause:** Your application expects values other than the mock's.

**Fix:** Set `ISSUER_URL` and `DEFAULT_AUDIENCE` in `/opt/auth0-mock/auth0-mock.sh` to match, then restart the service.

### The service fails to start

**Cause:** Usually port 8080 or 8443 is in use, or only one of `cert.pem` and `key.pem` exists.

**Fix:** Check `sudo journalctl -xeu auth0-mock.service`.

---

## Security Notes

- This is for **local development and testing only**. Never point a production system at it.
- The mock accepts any client secret, and its `/admin0` endpoints are unauthenticated. Anyone who can reach it can mint tokens, so the ports are published on `127.0.0.1` only.
- The signing key is generated on first start, readable only by the `auth0-mock` user, and not stored in this repository.

---

## Uninstall

```bash
cd /path/to/Data/auth0-mock
sudo ./uninstall.sh
```

The script asks before deleting data. Use `--purge-data` to delete it without asking, and `--remove-user` to also remove the service user.

---

## Additional Resources

- [auth0-mock documentation](https://sergiu.dev/auth0-mock/)
- [auth0-mock on GitHub](https://github.com/sergiught/auth0-mock)
- [auth0-mock on Docker Hub](https://hub.docker.com/r/sergiught/auth0-mock)
