<div align="center">

<img src="package/ICON_256.PNG" width="96" alt="Seerr icon">

# Seerr (Jellyseerr) for FygoOS

[Seerr](https://seerr.dev), the media request manager for Jellyfin, Plex and Emby (formerly Jellyseerr), packaged natively for the FygoOS (fnOS) App Center.

[![Release](https://img.shields.io/github/v/release/ValentinDoche/jellyseer-fygoos?include_prereleases&label=release)](../../releases/latest)

</div>

## Features

- **Opens in a FygoOS window** through the system gateway: no port to open, FygoOS login required, then Seerr's own login.
- **API for other apps on the NAS** at `http://127.0.0.1:<port>/app/seerr`, always on.
- **Optional external access** on the same port, for the people who send requests, remote access or a reverse proxy, and the choice to open the desktop icon in a FygoOS window or a new browser tab. Changes apply within 5 seconds.
- **No Docker**: Seerr built from its official sources, with its own Node.js, plus the shared FygoOS gateway. One package for ARM64 and x86-64.
- **Data in a `Seerr` shared folder**, visible in Files.
- **Updates through the package**: new Seerr releases are detected automatically and shipped as new packages.
- **Admin-only** desktop entry.

## Install

1. Download `seerr.fpk` from the [latest release](../../releases/latest), or [build it](#build).
2. In FygoOS, open **App Center → Manual install** and pick the file. The package is unsigned, so FygoOS shows a warning.
3. Open **Seerr** from the desktop and connect your Jellyfin, Plex or Emby server.

## Port and external access

The desktop window uses the FygoOS gateway at `/app/seerr/`, so it needs no port. Seerr also has a port (default 5055), set in **App Settings → Settings → Edit**:

- **External access off**: the port only answers on the NAS itself.
- **External access on**: other devices, remote access or a reverse proxy can reach Seerr on the port. You can then choose whether the desktop icon opens a FygoOS window or a new browser tab.

Seerr's URL prefix is `/app/seerr`; requests without it get it added, so `http://<NAS IP>:<port>/` works too. For links in notifications, set **Settings → General → Application URL** to the address your users open, with the prefix: `http://<NAS IP>:<port>/app/seerr`.

### Connecting Radarr and Sonarr

In Seerr's **Settings → Services**, add the FygoOS packages with hostname `127.0.0.1`, no SSL, and:

- Radarr: its port (default 7878), URL Base `/app/radarr`.
- Sonarr: its port (default 8989), URL Base `/app/sonarr`.

### Security

- The FygoOS window runs on the FygoOS origin: a flaw in Seerr's web UI could act with your FygoOS session. For a separate origin, turn on External access and open Seerr in a new browser tab, or use a reverse proxy on its own subdomain with HTTPS. The gateway also enforces a Content-Security-Policy that blocks injected scripts, which reduces but does not remove the risk.
- The new browser tab is plain HTTP. Beyond your LAN, put HTTPS in front with a reverse proxy.
- Seerr's `settings.json` (with its API key and those of Radarr and Sonarr) and database are in the `Seerr` shared folder: anyone who can open that folder in Files can read them.

## Updates

Seerr has no built-in updater; its **Version Check** setting only shows when a new version is out. New versions come as new packages in the App Center. A GitHub workflow checks for new Seerr releases every 8 hours and opens an issue when one is out.

## Build

Requirements: Linux x86-64 (WSL works), Go, Python 3, curl, git, xz and [fnpack](https://developer.fnnas.com/docs/cli/fnpack/). Node.js is downloaded.

```bash
FNPACK=/path/to/fnpack ./build.sh
```

Seerr publishes no binaries, so the script fetches the sources of the version in `package/manifest` (pinned by commit), applies `patches/base-path.patch` and builds them. It adds Node.js (checked against its published SHA-256) and the native modules for both architectures, compiles the gateway and packs `dist/seerr.fpk` (unsigned, for local install).

## How it works

Seerr can't listen on a Unix socket, which the FygoOS gateway needs, and has no URL prefix setting. So the package builds it with the prefix `/app/seerr`, Seerr listens on `127.0.0.1:45055`, and the shared gateway ([gateway-fygoos](https://github.com/ValentinDoche/gateway-fygoos)) forwards to it from the gateway socket and from the chosen port. Seerr itself is never exposed directly. The package holds Node.js for both architectures (`node-arm64/`, `node-amd64/`) and starts the one for the NAS.

| Path | Content |
|---|---|
| `patches/base-path.patch` | Makes Seerr work under `/app/seerr`. |
| `src/go.mod` | Pins the [gateway-fygoos](https://github.com/ValentinDoche/gateway-fygoos) version that `build.sh` compiles. |
| `package/manifest` | App metadata. |
| `package/cmd/` | Lifecycle scripts. `main` starts, stops and checks Seerr and the gateway; the callbacks save the settings; uninstall can delete Seerr's data. |
| `package/wizard/` | Install, settings and uninstall forms. |
| `package/app/ui/config` | Desktop entry using the FygoOS gateway (`/app/seerr`). |
| `tests/integration.sh` | Installs and runs the built package, then checks the socket, port, URL prefix, External access and desktop entry. |
| `tools/fixperms.py` | Sets file owners and modes in the `.fpk`. |

## Credits

[Seerr](https://github.com/seerr-team/seerr) by the Seerr team, MIT. This package ships Seerr built from its official sources with one change, the URL prefix (`patches/base-path.patch`). The icon is Seerr's. This repository adds the FygoOS packaging.
