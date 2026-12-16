# CIT Arcade

A small, self-hosted game library for the CIT community. People who can reach the server can browse and search the shared catalog, upload a single-file HTML game to play in the browser, or upload a Windows `.exe` file for other members to download. The arcade never runs executable files.

## Play online

Open the [CIT Arcade website](https://citkerr.github.io/cit-arcade/?local=1). This static version keeps games in each visitor's browser and does not share uploads. For a shared catalog, use the Docker Compose setup below.

## Choose a port

The default port is `8765`. Choose another available port with `-Port`:

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1 -Port 9000
```

Then open `http://127.0.0.1:9000`. Use an unprivileged port (1024–65535) when running as a regular user on Linux.

## Run locally from the HTML file

To open the arcade without starting a server, double-click `index.html`. The arcade and game uploads work directly in your browser, without installing anything.

This standalone mode keeps uploads in that browser's local storage on this computer; they are not shared with other browsers or devices. Browser storage quotas apply, and clearing browser data or local-file storage can remove saved games. Back up your game files separately.

## Run a shared local server

On Windows, double-click `Start Arcade.bat`. Press Enter to use port `8765`, or type an available port. It starts the server and opens the arcade in your browser. Keep the console window open while playing; press `Ctrl+C` there to stop the server. Uploaded games are saved in the `data` folder next to `server.ps1` and remain available after restarting the server.

Start the server manually instead:

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1 -Port 8765 -OpenBrowser
```

## Run the shared arcade on Linux

See the [Linux server guide](LINUX.md) for running the shared arcade with Docker Compose or directly with PowerShell 7.

## Share it on your local network

Run the server with a network listener and, optionally, your chosen port:

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1 -BindAddress 0.0.0.0 -Port 9000
```

Members on the same trusted network can visit `http://<this-computer's-local-IP>:9000` (find the address with `ipconfig`). Windows Firewall may need to allow PowerShell to accept local network connections. The default listener is local-only; changing the bind address is required for other devices to connect.

## Upload and safety notes

- Upload one `.html` or `.exe` file at a time. There is no application-level file size cap; practical limits depend on available disk space and the clients/network. HTML games must be self-contained to include their assets.
- HTML games run in a sandboxed frame with scripts enabled for gameplay, but without same-origin access to the arcade page. EXE files are downloads only and are never executed by the server; downloads use the game title as the filename.
- There are no accounts or upload passcodes: anyone who can reach this server can add games. Run it only on a trusted network and download/open files only from people you trust.
- This starter server uses plain HTTP and is designed for local or trusted-network use, not direct exposure to the public internet. Public hosting needs HTTPS, access controls, and a moderation/security plan.

## Data and troubleshooting

Game files and metadata are stored in `data`. Back up that folder to keep the catalog. If the chosen port is already in use, select another with `-Port` and use the same port in the URL. If the browser says it cannot reach the library, make sure the server is still running.
