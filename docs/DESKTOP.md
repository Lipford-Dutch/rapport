# Desktop workspaces

Rapport starts in **Local Workspace** on first launch. The bundled portable
Ruby runtime runs Rapport's Rails server on a free port on `127.0.0.1`. Your
SQLite databases, uploaded files, and `secret_key_base` stay in the platform
app data directory on this computer.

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

If the connection check fails, Rapport shows a recovery screen with **Retry**,
**Switch Server…**, and **Use Local Workspace** instead of a blank browser
error page. Rapport checks TCP reachability for HTTPS and leaves certificate
validation to the webview; for plain HTTP (`localhost` / `127.0.0.1` only), it
checks for an HTTP response.

## Security and storage

- **Origin-only URL validation:** Enter only the `https://` origin, including a
  port if needed (for example, `https://rapport.example.org` or
  `https://rapport.example.org:8443`). Credentials, paths, query strings, and
  fragments are rejected. Plain `http://` is permitted only for `localhost` and
  `127.0.0.1` during local development. Non-HTTP schemes (`javascript:`,
  `file:`, `data:`, `ftp:`) are rejected.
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
