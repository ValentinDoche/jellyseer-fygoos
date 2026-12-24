<div align="center">

<img src="package/ICON_256.PNG" width="96" alt="Seerr icon">

# Seerr for FygoOS

[Seerr](https://seerr.dev) (formerly Jellyseerr) lets the people who use your Jellyfin, Plex or Emby server ask for movies and series. This package installs it on FygoOS (fnOS), without Docker.

[![Release](https://img.shields.io/github/v/release/ValentinDoche/jellyseer-fygoos?label=release)](../../releases/latest)
[![Support me on Ko-fi](https://img.shields.io/badge/Ko--fi-Support_me-2EA44F?logo=kofi&logoColor=white)](https://ko-fi.com/valentindoche/donate)

<img src="docs/screenshots/hero-3.5.2-8.png" width="860" alt="FygoOS desktop with Seerr open in a window">

</div>

## Features

- Opens in a window on the FygoOS desktop, for administrators.
- Closed to your network by default.
- Can be opened to other devices, so that people can send requests from their phone or computer.
- Works on ARM64 and x86-64 NAS, with the same package.
- Keeps its data in a `Seerr` shared folder, visible in Files.

## Install

You need **FygoOS 1.2.1010 or later** (System Settings → Device Information shows your version).

1. Download `seerr.fpk` from the [latest release](../../releases/latest).
2. In FygoOS, open **App Center → Manual Install** and pick the file. FygoOS shows a warning because the package is not signed.
3. The form asks for **Port** and **External access**. Keep the defaults: you can change both later.
4. Open **Seerr** from the desktop and connect your Jellyfin, Plex or Emby server.
5. In Seerr, open **Settings → Services** and add Radarr and Sonarr. If you use [radarr-fygoos](https://github.com/ValentinDoche/radarr-fygoos) and [sonarr-fygoos](https://github.com/ValentinDoche/sonarr-fygoos), fill in:

| | Hostname | Port | URL Base |
|---|---|---|---|
| Radarr | `127.0.0.1` | `7878` | `/app/radarr` |
| Sonarr | `127.0.0.1` | `8989` | `/app/sonarr` |

These are the default ports. Leave **Use SSL** off.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/install-3.5.2-8.png" alt="Install form of Seerr, with the port and External access"></td>
    <td width="50%"><img src="docs/screenshots/app-center-3.5.2-8.png" alt="Page of Seerr in the App Center, with the Open and App Settings buttons"></td>
  </tr>
  <tr>
    <td align="center"><sub>Install form</sub></td>
    <td align="center"><sub>Seerr in the App Center</sub></td>
  </tr>
</table>

## Who can open Seerr

After the install, only FygoOS administrators can open Seerr, from the desktop. Nothing is open on your network.

Set up Seerr before you open it to your network: until then, the first person to sign in becomes its administrator.

To let other people send requests, go to **App Center → Installed → Seerr → App Settings**, then **Settings → Edit**, and turn on **External access**. They can then open `http://<NAS IP>:5055` from any device on your network and sign in to Seerr.

| | External access off | External access on |
|---|---|---|
| FygoOS desktop | Yes | Yes |
| Other apps on the NAS, at `http://127.0.0.1:5055` | Yes | Yes |
| Other devices on your network | No | Yes |

<div align="center">

<img src="docs/screenshots/settings-3.5.2-8.png" width="640" alt="Settings tab of Seerr in App Settings: port, External access and what the desktop icon opens, with the Edit button">

<sub>Click <b>Edit</b> to turn on External access</sub>

</div>

### Other settings

You find these in the same place:

- **Port**: 5055 by default. Change it if another app already uses it.
- **Desktop icon opens**: a FygoOS window, or a new browser tab. A new browser tab needs External access.

### Links in notifications (optional)

Seerr can send a message, by email or Discord for example, when a movie is available. To add a link to the movie in that message, Seerr needs to know its own address:

1. Turn on **External access**, so that the link opens on other devices.
2. In Seerr, open **Settings → General**.
3. In **Application URL**, enter `http://<NAS IP>:5055`, for example `http://192.168.1.20:5055`.

### Security

- Port 5055 uses HTTP, without encryption. To use Seerr from the internet, put a reverse proxy with HTTPS in front of it.
- The FygoOS window shares its address with FygoOS, so a security flaw in Seerr could reach your FygoOS session. The package blocks injected scripts to reduce this risk. Opening Seerr in a new tab avoids it.
- The `Seerr` shared folder contains API keys, including those of Radarr and Sonarr. Only share it with people you trust.

## Updates

Updates are not automatic. Download the new `seerr.fpk` from the [latest release](../../releases/latest) and install it the same way, over the old one: your data stays.

To be told about new versions, choose **Watch → Custom → Releases** at the top of this page on GitHub.

## For developers

### Build

You need Linux x86-64 (WSL works), Go, Python 3, curl, git, xz and [fnpack](https://developer.fnnas.com/docs/cli/fnpack/).

```bash
FNPACK=/path/to/fnpack ./build.sh
```

The result is `dist/seerr.fpk`. Seerr publishes no ready-made program, so the script downloads its official source code, builds it and adds Node.js for both processor types.

### How it works

Two programs run on the NAS:

1. **Seerr**, on port 45055. This port only answers on the NAS itself, even with External access on.
2. **The gateway** ([gateway-fygoos](https://github.com/ValentinDoche/gateway-fygoos)), which receives the visits from the FygoOS window and from port 5055, and passes them to Seerr.

FygoOS serves the app under `/app/seerr`, which Seerr doesn't support. `patches/base-path.patch` adds it. On port 5055, the gateway adds `/app/seerr` by itself.

A GitHub workflow checks for new Seerr versions every 8 hours and opens an issue for the maintainer.

| Path | Content |
|---|---|
| `package/` | What FygoOS installs: app details, start and stop scripts, settings forms, icons. |
| `patches/base-path.patch` | The change made to Seerr. |
| `src/go.mod` | The gateway version. |
| `tests/integration.sh` | Installs and runs the package, then checks it. |
| `tools/` | Scripts used by `build.sh`. |

## Credits

[Seerr](https://github.com/seerr-team/seerr) is made by the Seerr team (MIT license), and so is the icon. This repository only adds what FygoOS needs.
