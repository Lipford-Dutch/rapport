#!/usr/bin/env python3
"""Use the desktop app's own window: questions, a download, and signing in once.

Run by .github/workflows/release-desktop.yml with a build made for it:
  cargo build --release --locked --features tauri/custom-protocol,drive
On a Mac, pass a Rapport.app to use that one.
The app keeps its usual folders, so this refuses to run where Rapport was used.
"""
import json
import os
import queue
import subprocess
import sys
import threading
import time
from pathlib import Path

WINDOWS = os.name == "nt"
LOGIN = ("owner@example.test", "accept-pass-1")
# The only things a press just after an answer may reach: the list in shell.css.
TEXT_FIELD = (
    ':is(textarea, input:not([type]), input:is([type="text"], [type="email"], [type="tel"], [type="url"]))'
    ':not(:disabled, :read-only, [role], [list], [aria-haspopup], [draggable="true"], [data-action*="click"], '
    '[data-action*="down"], [data-action*="focus"], '
    ':is(a, button, summary, [role="button"], [role="link"], [draggable="true"]) *)'
)
OPEN = "document.querySelector('dialog.confirm-dialog[open]')"

# How long ago a page's first made-up press says it was, in milliseconds.
EARLIER = 10_000


def wait_for(what, check, seconds=30):
    deadline = time.monotonic() + seconds
    while not (result := check()):
        if time.monotonic() > deadline:
            raise SystemExit(f"Waited {seconds} s for {what}")
        time.sleep(0.1)
    return result


class Window:
    """The app, and the page in its window."""

    def __init__(self, exe, env):
        self.worst = None
        self.began = time.monotonic()
        self.app = subprocess.Popen([exe], env=env, text=True, encoding="utf-8",
                                    stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.results = queue.Queue()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.app.stdout:
            if line.startswith("drive: "):
                self.results.put(line.removeprefix("drive: "))
            else:
                print(line, end="", flush=True)
        self.results.put(None)

    def js(self, expression, seconds=20):
        """The value of an expression, or None if the page gives none."""
        try:
            self.app.stdin.write(f"(() => {{ try {{ return {expression} }} catch (e) {{ return null }} }})()\n")
            self.app.stdin.flush()
        except OSError:
            raise self.closed(expression) from None
        try:
            result = self.results.get(timeout=seconds)
        except queue.Empty:
            # Something it started can keep its output open after it has closed.
            code = self.app.poll()
            how = "" if code is None else f" and has closed (exit code {code})"
            raise SystemExit(f"The app gave no answer for {seconds:.0f} s{how} at: {expression}") from None
        if result is None:
            raise self.closed(expression)
        return json.loads(result.strip() or "null")

    def closed(self, expression):
        try:
            how = f"exit code {self.app.wait(timeout=5)}"
        except subprocess.TimeoutExpired:
            how = "but it is still running"
        return SystemExit(f"The app closed ({how}) at: {expression}")

    def quit(self):
        """Quits the app, which stops its server. Says so if it would not."""
        if self.app.stdin.closed:
            return  # The first quit failed and main's finally called us again.
        wrong = sys.exc_info()[1]  # Keep the first failure if the app also failed.
        forced = False
        try:
            self.app.stdin.close()
        except OSError:
            pass  # It has closed already.
        try:
            code = self.app.wait(timeout=30)
        except subprocess.TimeoutExpired:
            forced = True
            self.app.kill()
            code = self.app.wait()
        print(f"Desktop app exit code {code}", flush=True)
        if forced or code != 0:
            why = "The app did not quit" if forced else "The app failed on quit"
            message = f"{why} (exit code {code})"
            if not wrong:
                raise SystemExit(message)
            print(message, flush=True)

    def wait(self, expression, seconds=30):
        return wait_for(expression, lambda: self.js(expression), seconds)

    def open(self, seconds=180):
        """Waits for the workspace, and prints when each step of the start showed.

        The first answer comes only once there is a window. That can take long on
        a new Windows machine, so the whole start shares one limit.
        """
        shown = None
        while (left := self.began + seconds - time.monotonic()) > 0:
            page = self.js(
                "[location.hostname, document.readyState, document.body.innerText, "
                "Boolean(document.querySelector('#view-error:not(.hidden)'))]", left)
            if page and page[0] != "127.0.0.1" and page[3]:
                raise SystemExit(page[2])
            if page and page != shown:
                host, ready, text, _ = shown = page
                print(f"{time.monotonic() - self.began:6.1f} s  {host} {ready}: {' '.join(text.split())[:90]}", flush=True)
                if host == "127.0.0.1" and ready == "complete":
                    return
            time.sleep(0.1)
        raise SystemExit(f"Waited {seconds} s for the workspace to open")

    def visit(self, path, *, after_press=False):
        """Aim the next page at the half second after the previous page's last
        press, as if the first press there had started at now instead of EARLIER.
        """
        self.path = path
        self.worst = None
        if after_press:
            self.worst = self.js(
                f"window.pressedAt === undefined ? null : Date.now() - performance.now() + window.pressedAt + {EARLIER}"
            )
            if self.worst is None:
                # The driver gives null after five seconds. Opening again would lose the aim.
                note(f"No time from the previous page for {path}")
            else:
                time.sleep(max(0, self.worst / 1000 + 0.02 - time.time()))
        self.js("window.left = true")
        self.js(f"void (location.href = {json.dumps(path)})")
        self.wait("!window.left && document.readyState === 'complete' && !!window.Turbo")

    def sign_in(self):
        self.visit("/session/new")
        self.js(f"void (document.querySelector('[name=email_address]').value = '{LOGIN[0]}')")
        self.js(f"void (document.querySelector('[name=password]').value = '{LOGIN[1]}')")
        self.click("form[action='/session'] [type=submit]")
        self.wait("location.pathname !== '/session/new' && document.readyState === 'complete'")

    def back_shows_sign_in(self, private, times):
        """Goes back so many times: is the sign-in page all that can be read each time?"""
        for _ in range(times):
            self.js("void history.back()")
            # Sample the text the window returns. A flash between samples can go unseen.
            until, page = time.monotonic() + 2, None
            while time.monotonic() < until or not page:
                page = self.js("[location.pathname, document.body.innerText]") or page
                if page and private in page[1]:
                    return False
                time.sleep(0.02)
            self.wait("location.pathname === '/session/new' && document.body.innerText.includes('Password')")
        return True

    def click(self, selector):
        if not self.js(f"(document.querySelector({json.dumps(selector)}).click(), true)"):
            raise SystemExit(f"Nothing to click at {selector}")

    def answer(self, question, answer):
        self.wait(f"!!{OPEN}")
        asked = self.js(f"{OPEN}.querySelector('p').textContent")
        if asked != question:
            raise SystemExit(f"Asked {asked!r}, not {question!r}")
        self.wait(f"!{OPEN}.querySelector('[data-answer={answer}]').disabled")
        # A script's click goes through anything, so ask what a second press of
        # a double click would meet: nothing in the page, or a text field. Ask
        # all over the window too, since a text field there says nothing about the
        # rest: every 16 pixels, which can miss only what is smaller than that.
        behind, reached = self.js(
            f"(() => {{ const button = {OPEN}.querySelector('[data-answer={answer}]'); "
            "const box = button.getBoundingClientRect(); button.click(); "
            "const at = (x, y) => { const under = document.elementFromPoint(x, y); "
            "if (!under || under === document.documentElement) return 'nothing'; "
            f"return under.matches({json.dumps(TEXT_FIELD)}) ? 'a text field' : under.outerHTML.slice(0, 200) }}; "
            "let reached; for (let x = 8; x < innerWidth && !reached; x += 16) for (let y = 8; y < innerHeight && !reached; y += 16) "
            "{ const under = at(x, y); if (!['nothing', 'a text field'].includes(under)) reached = under } "
            "return [at(box.x + box.width / 2, box.y + box.height / 2), reached] })()"
        )
        if behind not in ("nothing", "a text field"):
            raise SystemExit(f"A second press on {answer!r} would reach {behind!r} behind the question")
        if reached:
            raise SystemExit(f"A press just after {answer!r} would reach {reached!r} elsewhere in the window")
        if behind == "a text field":
            note(f"a text field is right behind {answer!r}: {question[:40]}")
        self.wait(f"!{OPEN}")
        self.wait("!document.documentElement.classList.contains('just-answered')")

    def press_time(self, later):
        # Starting at now puts the first press 1,000 ms ahead. Even the longest sequence
        # here (1,000 + 250 + 1,000) now ends at least 7,750 ms behind the clock.
        return f"(window.pressedAt = (window.pressedAt ?? performance.now() - {EARLIER}) + {later})"

    def timed_press(self, later, action):
        # Measure in the same script as the press. Finding the control after
        # the page opens can itself take us past the half second.
        result = self.js(
            f"(() => {{ const at = {self.press_time(later)}; const ahead = at - performance.now(); "
            "if (ahead > 0) return [ahead]; "
            "Object.defineProperty(Event.prototype, 'timeStamp', { configurable: true, get: () => at }); "
            f"const now = Date.now(); {action} return [ahead, now, began] }})()"
        )
        if result is None:
            raise SystemExit(f"No answer to the press on {self.path}")
        if result[0] > 0:
            raise SystemExit(f"Press on {self.path} is {result[0]:.0f} ms ahead of the clock")
        _, now, began = result
        if self.worst is not None:
            if now is None:
                note(f"No time for the first press on {self.path}")
            else:
                late = now - self.worst
                if not 0 <= late < 500:
                    raise SystemExit(f"{self.path} first press missed the worst half second ({late:.3f} ms from its start)")
                print(f"{self.path} first press {late:.3f} ms into the worst half second", flush=True)
            self.worst = None
        return began

    def press(self, spot, later):
        """A press as a pointer makes it, so many milliseconds after the last: did the page take it?

        A script's click goes through anything, so it is made only if the press may begin.
        """
        return self.timed_press(
            later,
            f"const [x, y] = {json.dumps(spot)}; "
            "const under = document.elementFromPoint(x, y); "
            "const began = under.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, cancelable: true, "
            "isPrimary: true, pointerId: 1, pointerType: 'mouse', button: 0, clientX: x, clientY: y })); "
            "if (began) under.click();"
        )

    def acts_once(self, selector):
        """Presses twice at one spot: does the second press leave alone what lies there by then?"""
        spot = self.js(
            f"(() => {{ const control = window.firstPressed = document.querySelector({json.dumps(selector)}); "
            "control.scrollIntoView({ block: 'center' }); const box = control.getBoundingClientRect(); "
            "return [box.x + box.width / 2, box.y + box.height / 2] })()"
        )
        if not self.press(spot, 1000):
            raise SystemExit(f"The first press on {selector} was not taken")
        self.wait("!document.documentElement.ariaBusy && !document.querySelector('form[aria-busy]') && "
                  f"!window.firstPressed.contains(document.elementFromPoint(...{json.dumps(spot)}))")
        return not self.press(spot, 250)

    def press_enter(self, later):
        """Enter on what has the focus, so many milliseconds after the last: did the page take it?"""
        return self.timed_press(
            later,
            "const control = document.activeElement; const key = { key: 'Enter', bubbles: true, cancelable: true }; "
            "const began = control.dispatchEvent(new KeyboardEvent('keydown', key)); "
            "if (began) control.matches('a, button') ? control.click() : control.form?.requestSubmit(); "
            "control.dispatchEvent(new KeyboardEvent('keyup', key));"
        )

    def enter_acts_once(self, selector):
        """Enter twice on what puts the focus in a field: is the second one ignored, and a later one taken?"""
        self.js(f"document.querySelector({json.dumps(selector)}).focus()")
        if not self.press_enter(1000):
            raise SystemExit(f"The first Enter on {selector} was not taken")
        self.wait("document.activeElement.matches('input, select, textarea')")
        return not self.press_enter(250) and self.js("document.activeElement.matches('input, select, textarea')") \
            and self.press_enter(1000)

    def menu_fits(self, button):
        """Opens a menu: is it as tall as what is in it, and is its button in sight?"""
        self.click(button)
        menu = f"document.getElementById(document.querySelector({json.dumps(button)}).getAttribute('popovertarget'))"
        self.wait(f"'placed' in {menu}.dataset")
        height, content, covers = self.js(
            f"(() => {{ const menu = {menu}; const box = menu.getBoundingClientRect(); "
            f"const button = document.querySelector({json.dumps(button)}).getBoundingClientRect(); "
            "menu.style.height = 0; const content = menu.scrollHeight + menu.offsetHeight - menu.clientHeight; menu.style.height = ''; "
            "return [box.height, content, box.left < button.right && button.left < box.right "
            "&& box.top < button.bottom && button.top < box.bottom] })()"
        )
        print(f"{button}: {height:.0f} high, {content:.0f} needed{', covers its button' if covers else ''}", flush=True)
        return abs(height - content) <= 1 and not covers


def note(what):
    """Says it in the log and on the run's summary page."""
    print(f"NOTE {what}", flush=True)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as page:
            page.write(f"- Window test on {sys.platform}: {what}\n")


def check(what, passed):
    print(("PASS " if passed else "FAIL ") + what, flush=True)
    if not passed:
        raise SystemExit(1)


def main():
    # Windows prints in a narrow character set, and stops at any other character.
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    source = Path("desktop/src-tauri").resolve()
    if len(sys.argv) > 1:
        exe = Path(sys.argv[1]).resolve() / "Contents/MacOS/rapport-desktop"
    else:
        exe = source / "target/release" / ("rapport-desktop.exe" if WINDOWS else "rapport-desktop")
    ruby = source / "resources/ruby/bin" / ("ruby.exe" if WINDOWS else "ruby")
    rails = source / "resources/app"

    env = dict(os.environ)
    if WINDOWS:
        support = Path(env["APPDATA"])
        downloads = Path(env["USERPROFILE"]) / "Downloads"
    else:
        home = Path(env["RUNNER_TEMP"]) / "desktop-window"
        (home / "bin").mkdir(parents=True)
        # Stands in for the program that shows the folder.
        shower = home / "bin" / ("open" if sys.platform == "darwin" else "xdg-open")
        shower.write_text("#!/bin/sh\n")
        shower.chmod(0o755)
        env = {name: value for name, value in env.items() if not name.startswith("XDG_")}
        # macOS asks for the second one, not HOME.
        env.update(HOME=str(home), CFFIXED_USER_HOME=str(home), PATH=f"{home / 'bin'}:{env['PATH']}")
        support = home / ("Library/Application Support" if sys.platform == "darwin" else ".local/share")
        downloads = home / "Downloads"
        if sys.platform == "darwin":
            downloads.mkdir()
    data = support / "com.lipforddutch.rapport"
    if (data / "data").exists():
        raise SystemExit(f"Rapport was already used here: {data}")

    window = Window(exe, env)
    try:
        window.open()
        rails_env = dict(
            env, PATH=f"{ruby.parent}{os.pathsep}{env['PATH']}", RAILS_ENV="production", RAPPORT_DATA=str(data / "data"),
            SECRET_KEY_BASE=(data / "secret_key_base").read_text().strip(),
            BUNDLE_GEMFILE=str(rails / "Gemfile"), BUNDLE_PATH=str(rails / "vendor/bundle"),
            BUNDLE_DEPLOYMENT="true", BUNDLE_WITHOUT="development:test",
            BOOTSNAP_CACHE_DIR=str(data / "tmp/bootsnap"),  # Not in the app that is shipped next.
        )

        def runner(code):
            """The last line printed: without libvips the log puts one before it."""
            return subprocess.run([ruby, "bin/rails", "runner", "-"], input=code, text=True, cwd=rails,
                                  env=rails_env, check=True, timeout=120, stdout=subprocess.PIPE).stdout.splitlines()[-1]

        runner(f"""
            User.create!(name: "Owner", email_address: "{LOGIN[0]}", password: "{LOGIN[1]}", role: "owner")
            sam = User.create!(name: "Sam", email_address: "sam@example.test", password: "{LOGIN[1]}", role: "member")
            Company.create!(name: "Harbor Books")
            contact = Contact.create!(first_name: "Ada", last_name: "Example")
            stage = Pipeline.current.stages.first
            Deal.create!(name: "First deal", contact: contact, owner: sam, pipeline: stage.pipeline, stage: stage)
            3.times {{ |n| Task.create!(title: "Task #{{n + 1}}", owner: User.first, due_on: Date.current) }}
            contact.files.attach(io: StringIO.new("a file"), filename: "quote.txt", content_type: "text/plain")
            puts "ready"
        """)

        window.sign_in()

        window.visit("/deals/board")
        check("a card's menu sits beside its button", window.menu_fits("[aria-label='Move First deal']"))
        window.visit("/users")
        check("Reset password sits beside its button", window.menu_fits("[aria-label='Reset password for Sam']"))

        window.visit("/today")
        check("a double click on Done acts once", window.acts_once(".tasks li:nth-child(2) .task__check"))
        window.visit("/deals", after_press=True)
        check("a double click on a deal acts once", window.acts_once("tr[data-row-link-url]"))
        window.visit("/pipelines", after_press=True)
        check("a double click on Move down acts once", window.acts_once("[aria-label^='Move'][aria-label$='down']"))

        window.visit("/deals/1", after_press=True)
        check("Enter pressed twice acts once", window.enter_acts_once("[aria-label='Edit Owner']"))
        window.visit("/tasks", after_press=True)
        check("and on a link to another page", window.enter_acts_once(".task__edit"))

        window.visit("/companies")
        # Not sooner: it takes a second, and the pages above open at the worst moment.
        check("Done was counted once", runner("puts Task.done.count") == "1")
        window.click("tbody input[type=checkbox]")
        window.js("void (document.querySelector('[name=bulk_action]').value = 'archive')")
        window.click(".bulk-bar [type=submit]")
        window.answer("Archive 1 company? They can be restored from the Archived list.", "no")
        check("bulk archive asks, and no changes nothing",
              runner('puts Company.find_by!(name: "Harbor Books").archived?') == "false")

        remove = "form[data-turbo-confirm^='Remove quote.txt'] button"
        question = "Remove quote.txt? The file is deleted for good; only a backup can bring it back."
        window.visit("/contacts/1")
        window.click(remove)
        window.answer(question, "no")
        files = 'puts Contact.first.files.count'
        check("removing a file asks, and no changes nothing", runner(files) == "1")

        window.click("a[href*='/files/']")
        saved = downloads / "quote.txt"
        wait_for("the download", lambda: saved.exists() and saved.read_bytes() == b"a file")
        check("a download arrives and the window still answers", window.js("location.pathname") == "/contacts/1")

        window.click(remove)
        window.answer(question, "yes")
        window.wait(f"!document.querySelector({json.dumps(remove)})")
        check("yes removes the file", runner(files) == "0")

        for path in ("/contacts/1", "/companies", "/contacts/1"):
            window.visit(path)
        window.click("form[data-signs-out] button")
        window.wait("location.pathname === '/session/new'")
        check("after Sign out, Back shows the sign-in page", window.back_shows_sign_in("Ada Example", 3))

        window.sign_in()
        window.visit("/contacts/1")
        window.js("void (location.href = '/session/check')") # One word, without the app's scripts.
        window.wait("location.pathname === '/session/check' && document.readyState === 'complete' && document.body.innerText.trim() === 'no'")
        runner("Session.delete_all; puts 'ended'")
        check("and so it does once the session has ended", window.back_shows_sign_in("Ada Example", 1))
        window.sign_in()

        # Not on a Mac: it does not keep cookies in the home folder made above.
        if sys.platform != "darwin":
            window.quit()
            window = Window(exe, env)
            window.open()
            window.visit("/contacts/1")
            check("still signed in after quitting and opening again", window.js("location.pathname") == "/contacts/1")
    except SystemExit:
        log = data / "logs/desktop.log"
        print(f"--- {log}", log.read_text(errors="replace")[-8000:] if log.exists() else "none", sep="\n", flush=True)
        print("--- the page:", window.js("document.body.innerText"), flush=True)
        raise
    finally:
        window.quit()


if __name__ == "__main__":
    main()
