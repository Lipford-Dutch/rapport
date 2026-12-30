# Desktop app

The desktop app is rapport in its own window, with nothing else to install:
it carries its own Ruby and runs the same app on your computer. It can also
open a rapport server you already run, in place of a browser tab.

## Installing it

Download it from the
[latest release](https://github.com/Lipford-Dutch/rapport/releases/latest):

| Computer | File |
|---|---|
| Mac with Apple silicon (M1 or later) | `Rapport-<version>-macOS-arm64-signed.dmg`, signed and notarized by Apple |
| Windows (64-bit) | `Rapport-<version>-Windows-x64-setup.exe`, a signed installer |
| Linux (64-bit) | `Rapport-<version>-Linux-amd64.deb`, or `Rapport-<version>-Linux-x86_64.AppImage` for other distributions |

There is no build for Intel Macs; run rapport there [from the source or in
Docker](DEPLOY.md). To update, download the new release and install it over
the old one: your data stays where it is (see below).

## Local Workspace

Rapport starts in **Local Workspace** on first launch. The bundled portable
Ruby runtime runs Rapport's Rails server on a free port on `127.0.0.1` with
background jobs enabled (`SOLID_QUEUE_IN_PUMA=1`), so outbound webhooks,
Connected apps (Link) deliveries, and daily rotting and due-task events run
while the desktop app is open.

On first launch the Local Workspace has no account yet: create the owner and
pick a pack as in [First run](getting-started/first-run.md).

The desktop app does not include libvips, the library that makes small copies
of photos and logos, so it shows the originals. The start-up log then says
"requires the ruby-vips gem. Please add gem…". The gem is there; it is libvips
that is missing, and nothing needs adding.

## Local Workspace data, backups, and moving

Your SQLite databases, uploaded files, and `secret_key_base` stay in the
platform app data directory on this computer (for app identifier
`com.lipforddutch.rapport`):

| Operating system | Data folder (`RAPPORT_DATA`) |
|---|---|
| **macOS** | `~/Library/Application Support/com.lipforddutch.rapport/data/` |
| **Windows** | `%APPDATA%\com.lipforddutch.rapport\data\` |
| **Linux** | `${XDG_DATA_HOME:-~/.local/share}/com.lipforddutch.rapport/data/` |

Server profiles live in `server-profiles.json` inside the platform app config
directory (with `0600` permissions on Unix).

- **Open the data folder:** Choose **Workspace → Show data folder** to open
  your Local Workspace's `data/` directory in Finder, Explorer, or your file
  manager.
- **Back up now:** Choose **Workspace → Back up now…** and pick where to save
  the `.tar.gz` archive. It uses the same snapshot format as
  `bin/rapport backup` (safe while the Local Workspace is running) and includes
  the SQLite database, uploaded files, and a checksummed manifest.
- **Move to another computer or server:** Create a backup archive with
  **Workspace → Back up now…** and restore it on the target machine with
  `bin/rapport restore <archive.tar.gz> --force` (see
  [Backup and restore](getting-started/backup.md)). You
  can also quit Rapport and copy the entire `data/` folder and the
  `secret_key_base` file beside it to the new computer's app data directory.

## Downloads and CSV exports

CSV exports and attached files go straight to your Downloads folder, and the
folder then opens to show the file (on macOS and Windows with the file
selected). Nothing is overwritten: if the name is taken, the new file gets a
number, such as `contacts (1).csv`. On a Linux desktop that names no Downloads
folder, Rapport uses `~/Downloads` and creates it if needed.

macOS may ask once whether Rapport may use the Downloads folder. If you choose
**Don't Allow**, downloads fail with a message; you can change the answer in
**System Settings → Privacy & Security → Files and Folders**.

## Connect to a remote server

1. Choose **Workspace → Switch Server / Workspace…** or press **Cmd+Shift+S**
   on macOS or **Ctrl+Shift+S** on Windows and Linux.
2. Choose **Add Remote Server**. Enter an address such as
   `https://rapport.example.org` and an optional friendly name.
3. Choose **Save and connect** and sign in on the server's own login page.

Rapport remembers the active profile and saved remote servers across restarts.
Open the switcher again to edit or remove a saved address, return to the active
workspace, or switch back to **Local Workspace**. Switching servers does not
copy or sync data. Rapport stops the bundled local server (and any in-flight
database setup) when you connect to a remote server or quit, and starts it
again when you return to **Local Workspace**.

The local server also stops when the app is force quit or crashes. Only one
copy of the app at a time can use the Local Workspace: a second one says that
Rapport is already open. If an earlier server still holds the workspace and
Rapport cannot be sure that it is safe to stop, it starts nothing and says what
to do. An assistant connected with [`bin/rapport mcp`](MCP.md) does not get in
the way, except on Windows when another Ruby program is running too: Rapport
then cannot tell the two apart, and asks you to close the assistant's
connection or restart the computer.

A saved server is refused when the app no longer accepts its address, for
example one not written out in full (`https://127.1`). Rapport never opens it, but
keeps it in the list with a note, so you can see which server it was and its
name and address are not lost. Click **Edit** to correct the address, or
**Remove** to forget it. If it was the server in use, Rapport opens on the list
and starts nothing until you choose a server, even after you correct or remove
the refused one.

If the connection check fails, Rapport shows a recovery screen with **Retry**,
**Switch Server…**, and **Use Local Workspace** instead of a blank browser
error page. Rapport checks TCP reachability for HTTPS and leaves certificate
validation to the webview; for plain HTTP, it checks for an HTTP response.

## Security and storage

- **Origin-only URL validation:** Enter only the `https://` origin, including a
  port if needed (for example, `https://rapport.example.org` or
  `https://rapport.example.org:8443`). Credentials, paths, query strings, and
  fragments are rejected. Plain `http://` is permitted only for `localhost`,
  loopback (`127.0.0.1`, `[::1]`), private LAN ranges (RFC 1918
  `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, and RFC 4193 `fc00::/7`),
  and Tailscale (`100.64.0.0/10`, `*.ts.net`) after an explicit unencrypted
  connection warning. Public addresses always require `https://`. Non-HTTP
  schemes (`javascript:`, `file:`, `data:`, `ftp:`) are rejected.
- **Strict webview navigation:** The main window allows only the bundled
  launcher/switcher UI and the active server's exact scheme, host, and port.
  Other `http(s)` links open in your default system browser. Links with
  embedded credentials and non-HTTP schemes are blocked, and new-window popups
  open externally rather than spawning unguarded webviews.
- **Scoped desktop IPC:** Only the bundled local launcher UI can invoke desktop
  Tauri commands (`capabilities/default.json` has `"local": true` and no
  `"remote"` entries). Server pages — including the local Rails app — never
  receive desktop IPC access.
- **No password storage:** Rapport saves profile names, origin URLs, and the
  active selection in `server-profiles.json` inside the platform Tauri app
  config directory (created with `0600` permissions on Unix). Profiles contain
  no passwords or API tokens; the webview uses standard per-origin session
  cookies. Removing a profile does not sign you out — sign out first on a
  shared computer.
