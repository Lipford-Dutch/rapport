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
the old one: your data stays where it is. Back up first, with **Workspace →
Back up now…**.

## The first time you open it

Rapport starts in the **Local Workspace**: everything stays on this computer.
There is no account yet, so it asks you to create the owner and pick a pack, as
in [First run](getting-started/first-run.md).

If your team already has a rapport server, [connect to it](#connect-to-a-server)
instead.

## Every day

Open Rapport like any other app. Webhooks, connected apps and daily reminders
from the Local Workspace run only while the app is open.

Only one copy at a time can use the Local Workspace. A second one says
**Rapport is already open with this workspace.** Use the first window, or quit
it and try again.

If the app is force quit or crashes, just open it again. In rare cases it can't
be sure that an earlier copy has stopped. It then starts nothing and says what
to do.

## Downloads and exports

CSV exports and attached files go to your **Downloads** folder, and the folder
opens to show the file. Nothing is overwritten: if the name is taken, the new
file gets a number, such as `contacts (1).csv`.

A Mac may ask once whether Rapport may use the Downloads folder. If you choose
**Don't Allow**, downloads fail with a message. You can change the answer in
**System Settings → Privacy & Security → Files and Folders**.

## Back up

Choose **Workspace → Back up now…** and pick where to save the file. It holds
your records and uploaded files, and you can keep working while it is made.
Backups are not encrypted, so keep them where only you can read them.

## Move to another computer or server

Make a backup as above, then restore it on the other computer with
`bin/rapport restore <file> --force`. That needs rapport
[from the source or in Docker](DEPLOY.md) there. See
[Backup and restore](getting-started/backup.md#restore).

To move to the desktop app on another computer, copy the app's data instead:
[Moving the data folder](reference/desktop-technical.md#moving-the-data-folder).

## Connect to a server

1. Choose **Workspace → Switch Server / Workspace…**, or press **Cmd+Shift+S**
   on a Mac or **Ctrl+Shift+S** on Windows and Linux.
2. Press **Add Remote Server**. Type the address in full, such as
   `https://rapport.example.org`, and a name if you like.
3. Press **Save and connect** and sign in on the server's own page.

Rapport opens on the same server next time. Use the same menu to go back to the
**Local Workspace**, or to edit or remove a server. Switching does not copy
records from one to the other.

Update the server before the desktop apps that connect to it.

### A saved server is marked and won't open

The app no longer accepts its address, for example because it is not written
out in full (`https://127.1`). Press **Edit** to correct it, or **Remove** to
forget it. If it was the one you were using, Rapport opens on the list and waits
until you choose a server.

### Rapport can't reach the server

Press **Retry**, or choose **Switch Server…** or **Use Local Workspace**. The
server may be off, or you may need to be on the same network.

## More

Where the data is kept, which addresses are allowed and how the app protects
itself: [Desktop app: technical notes](reference/desktop-technical.md).
