# URLOpener

[![CI](https://github.com/revofu/URLOpener/actions/workflows/ci.yml/badge.svg)](https://github.com/revofu/URLOpener/actions/workflows/ci.yml)
[![Release](https://github.com/revofu/URLOpener/actions/workflows/release.yml/badge.svg)](https://github.com/revofu/URLOpener/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A small desktop quick-launcher for web services that run on known ports.
Type a host (e.g. `192.168.0.10`) once, then open any of your configured services
(`http://<host>:<port>`) with a single click. The list of services is a plain CSV file you can edit at any time.

Built with Flutter for **Windows** and **Linux** (macOS and web are supported by the code but not packaged).

## Features

- **One host, many services** – enter a host at the top; each list item opens `http://<host>:<port>`.
- **Fixed-host items** – items with their own `host` always open the same address, regardless of the input.
- **Smart tab reuse (desktop)** – with Chrome, Edge or Chromium installed, URLOpener focuses an already-open tab
  for the same address instead of opening duplicates (see [Browser integration](#browser-integration)).
- **Input history** – the last 20 hosts are remembered, offered as autocomplete, and can be removed individually or cleared.
- **CSV-based configuration** – edit the list in any editor or Excel; changes are applied when you return to the window.
- **Clear error reporting** – a malformed CSV is reported with its path and an "Open file" button instead of being silently ignored.

## Installation

Download the latest build from the [Releases page](https://github.com/revofu/URLOpener/releases/latest).

| Platform | File | Notes |
|---|---|---|
| Windows (x64) | `URLOpener-<version>-windows-x64-setup.exe` | Installer. Installs per-user, no admin rights required. |
| Windows (x64) | `URLOpener-<version>-windows-x64.zip` | Portable. Unzip and run `URLOpener.exe`. |
| Linux (x64, Debian/Ubuntu) | `urlopener_<version>_amd64.deb` | `sudo apt install ./urlopener_<version>_amd64.deb` |
| Linux (x64) | `urlopener-<version>-linux-x64.tar.gz` | Portable. Extract and run `URLOpener`. |

The Windows packages bundle the Visual C++ runtime DLLs, so no separate redistributable is needed.

## Usage

1. Enter a host in the **URL (host)** field, e.g. `192.168.0.10` or `example.com`.
   A leading `http://` / `https://` or trailing `/` is stripped automatically.
2. Click an item (or its **Open** button). The subtitle shows the exact URL that will be opened.

Toolbar buttons:

| Icon | Action |
|---|---|
| ⟳ Reload | Reload the item list from disk |
| 📝 Edit list | Open the user CSV in the default editor (created on first use) |
| 📂 Open folder | Open the settings folder in the file manager |

The 🕘 button in the input field shows the full history.

## Configuring the item list

The list is a UTF-8 CSV file with a header row:

```csv
title,host,port
Web UI,,3000
API,,3001
Google,www.google.com,80
```

| Column | Required | Meaning |
|---|---|---|
| `title` | yes | Label shown in the list |
| `host` | no | Fixed host. If empty, the host typed in the input field is used. |
| `port` | no | Port number. If empty, no port is added (HTTP default 80). |

Quoted fields (`"a,b"`) and escaped quotes (`""`) are supported. Empty rows are skipped.
When saving from Excel, choose **CSV UTF-8 (Comma delimited)**.

### Where the list is loaded from

The first file that exists wins:

| Priority | Source | Location |
|---|---|---|
| 1 | Environment variable | Path in `URLOPENER_ITEMS_CSV` |
| 2 | User settings file | Windows: `%APPDATA%\URLOpener\items.csv`<br>Linux: `$XDG_CONFIG_HOME/URLOpener/items.csv` (default `~/.config/...`)<br>macOS: `~/Library/Application Support/URLOpener/items.csv` |
| 3 | App folder | `items.csv` next to the executable (useful for administrators shipping a preset list) |
| 4 | Built-in default | [`assets/items.csv`](assets/items.csv) |

The active source is shown above the list. **Edit list** creates the user settings file if needed,
seeding it from the file currently in use.

## Browser integration

On desktop, URLOpener looks for Google Chrome, Microsoft Edge or Chromium and launches it with:

- a **dedicated profile** (`%LOCALAPPDATA%\URLOpener\browser-profile` on Windows, `~/.config/URLOpener/browser-profile` on Linux), and
- the **remote debugging port `9333`**, bound to `127.0.0.1` only.

This lets the app list open tabs and focus an existing tab whose scheme, host and port match, or open a new one.
Because a separate profile is used, your normal browser bookmarks, logins and extensions are not available in that window.

If no supported browser is found, or tab control fails, the URL is opened in the system default browser instead.

> **Security note:** while the URLOpener browser window is running, any local process can control it through port 9333.
> Avoid signing in to sensitive accounts in that browser window on shared machines.

## Building from source

### Requirements

- [Flutter](https://docs.flutter.dev/get-started/install) **3.50.1** (stable), Dart SDK `^3.14.0`
- **Windows:** Visual Studio 2022 with the *Desktop development with C++* workload;
  [Inno Setup 6](https://jrsoftware.org/isdl.php) for the installer (`winget install JRSoftware.InnoSetup`)
- **Linux:** `clang cmake ninja-build pkg-config libgtk-3-dev`, plus `dpkg-deb` for the `.deb`

### Run and test

```bash
flutter pub get
flutter run -d windows   # or: -d linux
flutter analyze
flutter test
```

### Package

The output is written to `dist/`. The version defaults to `version:` in `pubspec.yaml`.

```powershell
# Windows: installer + portable zip
powershell -ExecutionPolicy Bypass -File packaging\windows\build_windows.ps1
#   -Version 1.2.0   override version
#   -SkipBuild       package the existing build only
#   -NoInstaller     zip only (no Inno Setup needed)
```

```bash
# Linux: .deb + portable tar.gz
bash packaging/linux/build_deb.sh
#   VERSION=1.2.0    override version
#   SKIP_BUILD=1     package the existing build only
```

## CI / Releases

GitHub Actions workflows live in [`.github/workflows`](.github/workflows):

- **CI** (`ci.yml`) – on every push to `main` and on pull requests: `flutter analyze` and `flutter test`.
- **Release** (`release.yml`) – on a `v*` tag: runs the tests, builds the Windows and Linux packages in parallel,
  and publishes them to a GitHub Release with generated release notes.

To publish a release:

```bash
# 1. bump `version:` in pubspec.yaml and commit
git tag v1.0.1
git push origin main v1.0.1
```

Running **Release** manually from the Actions tab (`workflow_dispatch`) builds the packages as workflow artifacts without creating a release.

## Project structure

```
lib/
  main.dart            UI: host input, history, item list
  link_item.dart       LinkItem model, URL building, CSV parser
  items_config.dart    CSV source lookup and loading
  url_history.dart     Input history (shared_preferences)
  browser_tabs.dart    Chromium tab reuse via the DevTools protocol
assets/items.csv       Built-in default item list
packaging/             Windows (Inno Setup) and Linux (.deb) packaging scripts
test/                  Unit and widget tests
```

## License

[MIT](LICENSE) © 2026 revofu
