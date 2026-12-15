# Run CIT Arcade on a Linux server

CIT Arcade's server is a PowerShell script and runs on Linux with PowerShell 7 (`pwsh`). It needs no PowerShell modules or package dependencies. The server stores uploaded games in a `data` folder beside `server.ps1`.

## 1. Install PowerShell 7

Install `pwsh` for your Linux distribution using [Microsoft's PowerShell installation guide](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-linux). Confirm it is available:

```sh
pwsh --version
```

## 2. Copy the arcade files to the server

On the Linux server, create a directory and allow your SSH account to copy the files into it:

```sh
sudo mkdir -p /opt/cit-arcade
sudo chown "$USER":"$USER" /opt/cit-arcade
```

From Windows PowerShell in the project folder, copy the server and website files (replace `user` and `SERVER_IP`):

```powershell
scp .\server.ps1 .\index.html .\app.js .\styles.css user@SERVER_IP:/opt/cit-arcade/
```

Make sure the account that runs PowerShell can read those files and write to `/opt/cit-arcade/data` (the server creates `data` on first run).

## 3. Pick a port and start the arcade

Choose any available port from `1024` to `65535`. `8765` is the default; replace it with your choice in the `-Port` argument:

```sh
cd /opt/cit-arcade
pwsh -NoLogo -NoProfile -File ./server.ps1 -BindAddress 0.0.0.0 -Port 9000
```

The server listens on all network interfaces. From a device that can reach the Linux host, open `http://<server-ip>:9000`. Find the server's IP with `hostname -I`. If a firewall is enabled, allow your chosen TCP port only from the networks that should use the arcade (for example, with UFW: `sudo ufw allow from 192.168.1.0/24 to any port 9000 proto tcp`; replace that example subnet with your trusted network). Press `Ctrl+C` in the terminal to stop the server.

To keep the arcade local to the Linux host, omit `-BindAddress 0.0.0.0`; it defaults to `127.0.0.1`. To select another port, change `-Port 9000` and use that same port in the browser address and firewall rule.

## 4. Optional: run it with systemd

For a persistent service, create a dedicated account and writable data directory:

```sh
sudo useradd --system --user-group --home /opt/cit-arcade --shell /usr/sbin/nologin cit-arcade
sudo install -d -o cit-arcade -g cit-arcade /opt/cit-arcade/data
sudo chown -R cit-arcade:cit-arcade /opt/cit-arcade
```

Create `/etc/systemd/system/cit-arcade.service`:

```ini
[Unit]
Description=CIT Arcade
After=network.target

[Service]
Type=simple
User=cit-arcade
Group=cit-arcade
WorkingDirectory=/opt/cit-arcade
ExecStart=/usr/bin/pwsh -NoLogo -NoProfile -File /opt/cit-arcade/server.ps1 -BindAddress 0.0.0.0 -Port 9000
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/cit-arcade/data

[Install]
WantedBy=multi-user.target
```

Change `9000` in `ExecStart` to select a different port. Then enable and start the service:

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now cit-arcade
sudo systemctl status cit-arcade
```

View logs with `sudo journalctl -u cit-arcade -f`. Uploaded games persist in `/opt/cit-arcade/data`; back up that directory.

## Security notes

Uploads are open to anyone who can reach the server, and the site uses plain HTTP without accounts. Run it on a trusted network; do not expose it directly to the public internet. If public access is required, put it behind a properly configured HTTPS reverse proxy with authentication and restrict direct access to the PowerShell server. HTML games are sandboxed browser content; `.exe` files are download-only and do not run on the Linux server.
