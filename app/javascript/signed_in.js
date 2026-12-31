import { Turbo } from "@hotwired/turbo-rails"

// Once a person is signed out, nothing of their pages is shown or comes back.
//
// Each signed-in page carries the id of its person, and each answer says whom it
// is for (authentication.rb): that person, another one, or "nobody".

// The tabs of a browser share who is signed in: the id of the person, or "nobody"
// after Sign out, and nothing else. A tab that could not write it leaves a cookie
// that says so, and names nobody, as signing in needs cookies anyway: from then on,
// until the browser's session ends, no tab believes the shared value.
const SHARED = "rapport:signed-in"
const UNSHARED = "rapport_unshared=1"
const NEUTRAL = "rapport" // the title of a hidden page, as in _signed_in_script
const LIMIT = 5000 // ms the server has to say whether a page may be shown again
const root = document.documentElement
let asking = false
let held = false // whether a page of Turbo's waits for the server's word
let visits = 0
let latest = null // the address of the last visit
let inSight = null // the title when it began

const meta = (name) => document.head.querySelector(`meta[name="${name}"]`)
const person = () => meta("signed-in-as")?.content

function tell(whom) {
  try { window.localStorage.setItem(SHARED, whom) } catch {
    document.cookie = `${UNSHARED}; path=/; samesite=lax${window.location.protocol === "https:" ? "; secure" : ""}`
    try { window.localStorage.removeItem(SHARED) } catch {} // The other tabs hear of that.
  }
}

// Null when nobody can say.
function heard() {
  if (document.cookie.split("; ").includes(UNSHARED)) return null
  try { return window.localStorage.getItem(SHARED) } catch { return null }
}

// An answer without the header, such as a proxy's error page, says nothing.
export function isForThisPage(response) {
  const whom = response.headers.get("X-Signed-In-As")
  if (!person() || !whom || whom === person()) return true
  if (whom === "nobody") saySignedOut()
  else window.location.reload()
  return false
}

// An answer for a part of the page must be for its person. A whole page replaces
// this one, whoever it is for. But Turbo keeps the pages visited, to show them on
// Back without asking: they go, and this one is not kept, before the page of
// somebody else or the sign-in page is drawn.
const forPart = new WeakSet()
document.addEventListener("turbo:before-fetch-request", ({ target, detail }) => {
  if (detail.fetchOptions.headers["Turbo-Frame"]) forPart.add(target)
  else forPart.delete(target)
})
document.addEventListener("turbo:before-fetch-response", (event) => {
  const { response } = event.detail.fetchResponse
  const whom = response.headers.get("X-Signed-In-As")
  if (whom && whom !== "nobody") tell(whom)
  if (forPart.has(event.target)) {
    if (!isForThisPage(response)) event.preventDefault()
  } else if (person() && ![ person(), null ].includes(whom)) {
    meta("turbo-cache-control").content = "no-cache"
    Turbo.cache.clear()
  }
})

// On Back and Forward Turbo draws a page it kept without a request. So that page
// waits here for the server's word, each time. It is a copy made in this document;
// a page just fetched comes in one of its own, and has the server's word already.
//
// Turbo draws nothing else while a page waits. So the page is drawn on a "yes", if
// it is still the one wanted; in every other case this document is left, by loading
// a page in full: at once, or from the note if nobody can say. Turbo has set the
// waiting page's title already, which may be a customer's name, so it waits too.
document.addEventListener("turbo:visit", ({ detail }) => {
  visits += 1
  latest = detail.url
  inSight = document.title
})
document.addEventListener("turbo:before-render", async (event) => {
  if (!person() || event.detail.newBody.ownerDocument !== document) return

  event.preventDefault()
  held = true
  const visit = visits
  const { title } = document
  document.title = root.classList.contains("put-away") ? NEUTRAL : inSight
  if (!await stillSignedIn()) return
  if (visits !== visit) return leave()
  held = false
  document.title = title
  event.detail.resume()
})

// A page drawn while the page was hidden is hidden too, and took the note away.
document.addEventListener("turbo:render", () => {
  if (!root.classList.contains("put-away")) return

  root.dataset.title = document.title
  document.title = NEUTRAL
  showAgain()
})

// Loads the page last asked for, or the one whose address the browser shows.
function leave() {
  if (held && latest !== window.location.href) window.location.assign(latest)
  else window.location.reload()
}

// Sign out takes the browser's other tabs to the sign-in page. A tab that hears of
// another person, or that the value is gone, hides its page there and then, in the
// background, so that it is not seen when somebody comes back to the tab.
document.addEventListener("turbo:submit-end", ({ target, detail: { success } }) => {
  if (success && target.matches("[data-signs-out]")) tell("nobody")
})
window.addEventListener("storage", ({ key, newValue }) => {
  if (![ SHARED, null ].includes(key) || !person() || newValue === person()) return // Null: all is gone.
  if (newValue === "nobody") return window.location.replace(meta("signed-in-as").dataset.signIn)
  window.putAway()
  cameBack()
})

// The browser may show a page again on Back without asking the server: as it was
// left (persisted), or from its file store. It is hidden as it is left, or before
// it is drawn (_signed_in_script), also from a screen reader, until the server
// says that its person is still signed in.
window.addEventListener("pagehide", ({ persisted }) => {
  if (persisted) window.putAway()
})
window.addEventListener("pageshow", async ({ persisted }) => {
  if (persisted && root.classList.contains("put-away") && await showAgain()) renewToken()
})
// Nor does Back put an address or a password that was typed back into the sign-in page.
window.addEventListener("pageshow", ({ persisted }) => {
  if (person() || !(persisted || performance.getEntriesByType("navigation")[0]?.type === "back_forward")) return
  for (const form of document.forms) form.reset()
})
if (root.classList.contains("put-away")) showAgain()
else if (person()) tell(person())

// One question at a time: a page shown again also gets the focus.
async function showAgain() {
  if (asking) return false

  asking = true
  const yes = await stillSignedIn()
  asking = false
  if (!yes) return false

  tell(person())
  if (held) { // What is hidden here is not the page of this address.
    leave()
    return false
  }
  document.querySelector(".put-away-note")?.remove()
  document.title = root.dataset.title
  delete root.dataset.title
  root.classList.remove("put-away")
  if (window.focusLeft?.isConnected) window.focusLeft.focus({ preventScroll: true }) // Hiding took it.
  return true
}

// If not, the page in sight goes: to sign-in, or behind a note if nobody can say.
async function stillSignedIn() {
  const answer = await askServer()
  if (answer === "yes") return true

  window.putAway()
  if (answer === null) sayUnknown()
  else window.location.reload()
  return false
}

// "yes", "no", or null when the server does not say.
async function askServer() {
  const { content, dataset } = meta("signed-in-as")
  const limit = new AbortController()
  const timer = window.setTimeout(() => limit.abort(), LIMIT)
  try {
    const response = await fetch(`${dataset.check}?person=${encodeURIComponent(content)}`, { cache: "no-store", signal: limit.signal })
    return response.ok ? await response.text() : null
  } catch {
    return null
  } finally {
    window.clearTimeout(timer)
  }
}

// Whoever has signed in again in another tab goes on here with what they typed:
// the page only needs the new session's token for its forms.
async function renewToken() {
  try {
    const response = await fetch(window.location.href, { headers: { Accept: "text/html" }, cache: "no-store" })
    if (response.headers.get("X-Signed-In-As") === "nobody" || !isForThisPage(response)) return
    const page = new DOMParser().parseFromString(await response.text(), "text/html")
    const token = page.querySelector("meta[name=csrf-token]")?.content
    if (!token) return
    meta("csrf-token").content = token
    document.querySelector(".signed-out-note")?.remove()
  } catch {} // Offline: the note stays, and the next return asks again.
}

// Whoever comes back to a tab asks too: the session may have ended meanwhile.
// Without an answer the page stays, as it was in sight all along. But it is hidden
// first unless the tabs' shared value names its person: not if it names another one,
// is missing, or cannot be read.
async function cameBack() {
  if (document.hidden || asking || !person()) return
  if (heard() !== person()) window.putAway()
  if (root.classList.contains("put-away")) {
    if (await showAgain()) renewToken()
    return
  }
  if (document.querySelector(".signed-out-note")) return renewToken()

  asking = true
  const answer = await askServer()
  asking = false
  if (root.classList.contains("put-away")) return cameBack() // Hidden meanwhile.
  if (answer !== "no" || document.querySelector(".signed-out-note")) return
  window.putAway()
  window.location.reload()
}
window.addEventListener("focus", cameBack)
document.addEventListener("visibilitychange", cameBack)

function saySignedOut() {
  if (document.querySelector(".signed-out-note")) return
  const link = Object.assign(document.createElement("a"), { href: meta("signed-in-as").dataset.signIn, target: "_blank", className: "button", textContent: "Sign in" })
  const note = build("div", "signed-out-note", "You are signed out. Sign in again to go on; what you typed is still here.", link)
  note.setAttribute("role", "alert")
  // An open dialog takes every press; what is outside it takes none.
  ;([ ...document.querySelectorAll("dialog[open]") ].pop() || document.body).append(note)
}

function sayUnknown() {
  if (document.querySelector(".put-away-note")) return
  const button = Object.assign(document.createElement("button"), { type: "button", className: "button button--primary", textContent: "Load the page again" })
  // One press, one load, also of a double click. But if that load hangs, press again.
  let last = -Infinity
  button.addEventListener("click", ({ timeStamp }) => {
    if (timeStamp - last < 500) return
    last = timeStamp
    leave()
  })
  const note = build("dialog", "put-away-note", "Could not check that you are still signed in. The page is hidden until that is known.", button)
  note.setAttribute("role", "alertdialog")
  note.setAttribute("aria-label", note.querySelector("p").textContent)
  // It stays until there is an answer, whatever closes it.
  note.addEventListener("close", () => { if (note.isConnected) note.showModal() })
  // A press beside the button would leave the focus on nothing.
  note.addEventListener("mousedown", (event) => { if (event.target !== button) event.preventDefault() })
  note.addEventListener("click", (event) => event.stopPropagation()) // Menus close on a click elsewhere in the page.
  // Above whatever dialog is open, which stays as it is, with what was typed there:
  // the last one to open takes every press. It would close a popover it is not in.
  const home = [ ...document.querySelectorAll(":popover-open") ].pop() || document.body
  home.append(note)
  note.showModal()
}

// Keys would still reach what is hidden, and the app's shortcuts. What a key does
// itself goes only to the note's button: Enter and Space, once if it is held down, and
// not at all if that began before the note was there. And every key gives the button
// the focus, also if it was lost. So Tab stays there. The browser keeps its shortcuts.
let pressing = null // The key that went down on the button.
window.addEventListener("keydown", (event) => {
  const button = document.querySelector(".put-away-note button")
  if (!event.repeat) pressing = event.target === button ? event.key : null
  if (!root.classList.contains("put-away")) return

  event.stopImmediatePropagation()
  if (event.ctrlKey || event.metaKey || event.altKey || /^F\d/.test(event.key)) return
  // Enter presses again with each repeat, Space only when it is let go.
  const takes = event.repeat ? [ " " ] : [ "Enter", " " ]
  if (event.target !== button || pressing !== event.key || !takes.includes(event.key)) event.preventDefault()
  button?.focus()
}, true)

function build(tag, className, sentence, control) {
  const note = document.createElement(tag)
  note.className = className
  const text = document.createElement("p")
  text.textContent = sentence
  note.append(text, control)
  return note
}
