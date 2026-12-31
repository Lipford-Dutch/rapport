# Desktop app

The desktop app is rapport in its own window, with nothing else to install:
it carries its own Ruby and runs the same app on your computer. It can also
open a rapport server you already run, in place of a browser tab.

## Installing it

Download it from the
[latest release](https://github.com/Lipford-Dutch/rapport/releases/latest):

| Computer | File |
|---|---|
| Mac with Apple silicon (M1 or later), macOS 15 or newer | `Rapport-<version>-macOS-arm64-signed.dmg`, signed and notarized by Apple |
| Windows (64-bit) | `Rapport-<version>-Windows-x64-setup.exe`, a signed installer |
| Linux (64-bit) | `Rapport-<version>-Linux-amd64.deb`, or `Rapport-<version>-Linux-x86_64.AppImage` for other distributions |

There is no build for Intel Macs; run rapport there [from the source or in
Docker](DEPLOY.md). To update, download the new release and install it over
the old one: your data stays where it is. Back up first, with **Workspace →
Back up now…**.

On a Mac you need Apple silicon and macOS 15 or newer. For an earlier macOS on
Apple silicon, stay on 0.5.5.

The Linux AppImage runs on Ubuntu 24.04 or newer and needs `tzdata`.
Installing the `.deb` with apt brings in `tzdata` for you.
If Rapport asks for the list of time zones, install `tzdata` and press **Retry**.

## The first time you open it

On Windows, the first start can take up to a minute, and the window may take
about 15 seconds to appear. Please wait; do not open the app again.

Rapport starts in the **Local Workspace**: everything stays on this computer.
There is no account yet, so it asks you to create the owner and pick a pack, as
in [First run](getting-started/first-run.md).

If your team already has a rapport server, [connect to it](#connect-to-a-server)
instead.

## Every day

Open Rapport like any other app. If its local server stops unexpectedly,
press **Retry** to return to the page you were on.

Webhooks, connected apps and daily reminders from the Local Workspace stop when
you quit the app, and also while you are [connected to a
server](#connect-to-a-server). On the Mac, closing the window quits the app, so
they stop then too.

Opening Rapport again brings its window to the front. Only one copy at a time
can use the Local Workspace. A different copy, such as an earlier version, says **Rapport
is already open with this workspace. Use that window, or quit it and then try
again here.** Once the first is closed, press **Retry**. Or press **Switch
server…** to use a server in this window.

If the app is force quit or crashes, just open it again. In rare cases it can't
be sure that an earlier copy has stopped. It then starts nothing and says what
to do. On a Mac it says **Rapport's server from an earlier run is still using
this workspace. Restart the computer, then open Rapport again.** If it could not
find out what is using the workspace, it says so. Quit Rapport if it is open in
another window, and restart the computer only if that does not help.

## Downloads and exports

CSV exports and attached files go to your **Downloads** folder, and the folder
opens to show the file. An export has the date in its name, such as
`contacts-2026-12-30.csv`. Nothing is overwritten: if the name is taken, the new
file gets a number, such as `contacts-2026-12-30 (1).csv`.

A Mac may ask once whether Rapport may use the Downloads folder. If you choose
**Don't Allow**, downloads fail. You can change the answer in **System Settings →
Privacy & Security → Files and Folders**.

If you see **Download failed**, the file could not be saved to your Downloads
folder. Check that Rapport may use that folder and that the disk has room, then
try again.

## Back up

Choose **Workspace → Back up now…** and pick where to save the file. When it is
done you see **Backup complete**, with the place it was saved. The file holds
your records and uploaded files, and you can keep working while it is made.
Backups are not encrypted, so keep them where only you can read them.

**This does not back up a server.** It always saves the Local Workspace, even
while you are connected to a server. Then the save panel and the message at the
end both say that the server is not in the backup. To back up a server, follow
[Backup and restore](getting-started/backup.md) on the server itself. If there
is no Local Workspace on this computer yet, the app says that there is nothing
to back up.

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
2. Press **Add a server**. Type the address in full, such as
   `https://rapport.example.org`, and a name if you like. Without `https://` Rapport
   asks you to enter the full address.
3. Press **Save and connect** and sign in on the server's own page.

A server on your home or office network may have an `http://` address. For that
you must also tick **I understand this connection is not encrypted.**

Rapport opens on the same server next time. Use the same menu to go back to the
**Local Workspace**, or to edit or remove a server. Switching does not copy
records from one to the other.

Update the server before the desktop apps that connect to it.

### A saved server is marked and won't open

The message says **Rapport no longer accepts this address. Edit it to use this server again.** One
reason is an address that is not written out in full, such as `https://127.1`.
Press **Edit**, correct it, press **Save changes**, then **Connect**. Or press
**Remove** to forget it. If it was the one you were using, Rapport opens on the list and waits
until you choose a server.

### Could not reach the server

Press **Retry**, or choose **Switch server…** or **Use local workspace**. The
server may be off, or you may need to be on the same network.

## More

Where the data is kept, which addresses are allowed and how the app protects
itself: [Desktop app: technical notes](reference/desktop-technical.md).
