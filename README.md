# Shadowra

## Donate 
https://donate.shadowra.de/Shadowra
https://www.paypal.com/paypalme/shadowrade

# Shadowra Protocol Specification (`shadowra://`)

## Version 1.0.0

## URI Format

```
shadowra://<host>/<namespace>/<resource>?<query>#<fragment>
```

| Component   | Required | Default        | Description                        |
|-------------|----------|----------------|------------------------------------|
| `host`      | yes      | `shadowra.de` | Target node in the Shadowra network |
| `namespace` | yes      | `app`          | Resource category (see below)      |
| `resource`  | no       | —              | Path to the specific resource      |
| `query`     | no       | —              | Key-value parameters               |
| `fragment`  | no       | —              | Client-side anchor                 |

### Examples

```
shadowra://shadowra.de/app/dashboard
shadowra://shadowra.de/api/users/42?fields=name,email
shadowra://shadowra.de/stream/telemetry?channel=alpha
shadowra://shadowra.de/file/docs/spec.pdf
shadowra://node1.shadowra.de/node/status
shadowra://shadowra.de/mesh/topology?format=json
```

## Namespaces

| Namespace | Purpose                           | Operations                              |
|-----------|-----------------------------------|-----------------------------------------|
| `app`     | Web application pages             | GET, HEAD                               |
| `api`     | Programmatic API                  | GET, POST, PUT, DELETE, PATCH           |
| `stream`  | Real-time WebSocket streams       | CONNECT, SUBSCRIBE, PUBLISH             |
| `file`    | Distributed file storage          | GET, PUT, DELETE, LIST                  |
| `node`    | Mesh node discovery & management  | GET, REGISTER, HEARTBEAT, DEREGISTER   |
| `mesh`    | Network topology & routing        | GET, SYNC, ROUTE                        |

## Network Defaults

| Setting          | Value    |
|------------------|----------|
| Default port     | 7700     |
| TLS port         | 7743     |
| DNS suffix       | `.shadowra.de` |
| TLS minimum      | TLS 1.2  |
| Request timeout  | 15s      |
| Max connections  | 128      |
| SPHPORT          | 646      |

## Directory Layout

```
protocol/
├── conf/
│   ├── shadowra-protocol.conf   # Master configuration
│   ├── namespaces.conf          # Namespace definitions
│   └── mime-types.conf          # MIME type mappings
├── handlers/
│   ├── shadowra-handler.sh      # Linux URI handler
│   └── shadowra-handler.ps1     # Windows URI handler
├── scripts/
│   ├── install-linux.sh         # Linux installer
│   ├── install-windows.ps1      # Windows installer
│   ├── uninstall-linux.sh       # Linux uninstaller
│   ├── uninstall-windows.ps1    # Windows uninstaller
│   ├── shadowra-auth.sh         # Linux auth CLI
│   └── shadowra-auth.ps1        # Windows auth CLI
├── lib/
│   ├── shadowra-uri.sh          # Bash URI utilities
│   └── ShadowraUri.psm1         # PowerShell URI module
├── registry/
│   └── shadowra-protocol.reg    # Windows registry template
└── PROTOCOL.md                  # This file
```

## Installation

### Linux

```bash
sudo ./protocol/scripts/install-linux.sh
```

Registers `shadowra://` via XDG desktop entry, installs handler to `/usr/local/bin/`, config to `/etc/shadowra/`.

### Windows (Administrator PowerShell)

```powershell
.\protocol\scripts\install-windows.ps1
```

Registers `shadowra://` in the Windows registry (`HKLM\SOFTWARE\Classes\shadowra`), installs handler to `Program Files\Shadowra\`.

## Authentication

```bash
# Linux
shadowra-auth login
shadowra-auth status
shadowra-auth refresh
shadowra-auth logout

# Windows
.\shadowra-auth.ps1 login
.\shadowra-auth.ps1 status
```

Tokens are stored in `~/.shadowra/auth_token` (Linux) or `%USERPROFILE%\.shadowra\auth_token` (Windows).

## Testing

```bash
# Resolve an app URI
shadowra-handler shadowra://shadowra.de/app/dashboard

# Hit an API endpoint
shadowra-handler shadowra://shadowra.de/api/status

# Connect to a stream
shadowra-handler shadowra://shadowra.de/stream/events?channel=main
```
