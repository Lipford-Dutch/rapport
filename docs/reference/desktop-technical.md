# Desktop app: technical notes

For whoever looks after the computers. Everyday use is in
[Desktop app](../DESKTOP.md).

## The local server

The app carries its own Ruby and runs Rapport's Rails server on the last port it used if free, or a new one on
`127.0.0.1`, with background jobs in the same process
(`SOLID_QUEUE_IN_PUMA=1`). Outbound webhooks, connected apps, and daily rotting
and due-task events run only while this server does.

The server stops when you quit, when you connect to a remote server, and when
the app is force quit or crashes. It starts again when you return to the
**Local Workspace**.

Only one copy of the app at a time can use the Local Workspace. If an earlier
server still holds it and Rapport cannot be sure that it is safe to stop, it
starts nothing and says what to do. "Could not find out" means that the system
did not say what holds the workspace, which can also be an open copy of the
app. An assistant connected with
[`bin/rapport mcp`](../MCP.md) does not get in the way, except on Windows when
another Ruby program is running too: Rapport then cannot tell the two apart,
and asks you to quit any other open Rapport and close the assistant's
connection, and to restart the computer only if that does not help.

The app does not include libvips, the library that makes small copies of photos
and logos, so it shows the originals. The start-up log then says "requires the
ruby-vips gem. Please add gem…". The gem is there; it is libvips that is
missing, and nothing needs adding.

## The oldest systems

The release workflow checks the compiled files and starts the finished
installers on these systems before publishing.

| System | Oldest | Started on |
|---|---|---|
| **macOS** | 15, Apple silicon | macOS 15 |
| **Linux** | Ubuntu 24.04, or another system with glibc 2.39 | a minimal Ubuntu 24.04 |
| **Windows** | Windows 10 | Windows Server 2022 and 2025 |

The `.deb` brings in every package it needs. The AppImage cannot. It carries GTK
and WebKit, and takes the rest from the system, where a normal desktop has it.
On a minimal Ubuntu, install `libgtk-3-0t64`, `libgl1`, `libegl1`, `libgles2`
and `tzdata` first.

The release workflow asks the installed program for its version and runs
`bin/rapport version` with the bundled Ruby. The server must report both the
version and the first seven characters of the commit chosen for the build.

## Where the data is

The databases, uploaded files and `secret_key_base` are in the app's data
folder (app identifier `com.lipforddutch.rapport`):

| Operating system | Data folder (`RAPPORT_DATA`) |
|---|---|
| **macOS** | `~/Library/Application Support/com.lipforddutch.rapport/data/` |
| **Windows** | `%APPDATA%\com.lipforddutch.rapport\data\` |
| **Linux** | `${XDG_DATA_HOME:-~/.local/share}/com.lipforddutch.rapport/data/` |

**Workspace → Show data folder** opens it. Saved servers are in
`server-profiles.json` in the app's config folder (mode `0600` on macOS and
Linux). Rapport saves a damaged file as `server-profiles.json.bad` before
starting a new one. If it cannot read the file, it leaves it alone.

**Workspace → Back up now…** writes the same `.tar.gz` as `bin/rapport backup`:
the database, uploaded files and a manifest with checksums.

On a Linux desktop that names no Downloads folder, downloads go to
`~/Downloads`, which is created if needed.

### Moving the data folder

Quit Rapport on both computers. Copy the whole `data/` folder, and the
`secret_key_base` file beside it, to the same place on the new computer.

## Checking a server

Before it opens a saved server, Rapport checks that it answers. For `https://`
it checks the TCP connection and leaves the certificate to the web view; for
`http://` it checks for an HTTP response. If the check fails it shows **Retry**,
**Switch server…** and **Use local workspace**.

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
  open in the browser only for other sites. The app must be in front and can
  open at most one link every two seconds and five a minute.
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
