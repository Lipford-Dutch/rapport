import { Turbo } from "@hotwired/turbo-rails"

// Once a person is signed out, nothing of their pages is shown or comes back.
//
// Each signed-in page carries the id of its person, and each answer says whom it
// is for (authentication.rb): that person, another one, or "nobody".
const SIGNED_OUT = "rapport:signed-out" // Tells the browser's other tabs.
const LIMIT = 5000 // ms the server has to say whether a page may be shown again
const root = document.documentElement

const meta = (name) => document.head.querySelector(`meta[name="${name}"]`)
const person = () => meta("signed-in-as")?.content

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
  if (forPart.has(event.target)) {
    if (!isForThisPage(response)) event.preventDefault()
  } else if (person() && ![ person(), null ].includes(response.headers.get("X-Signed-In-As"))) {
    meta("turbo-cache-control").content = "no-cache"
    Turbo.cache.clear()
  }
})

// Pressing Sign out signs out every tab of this browser.
document.addEventListener("turbo:submit-end", ({ target, detail: { success } }) => {
  if (!success || !target.matches("[data-signs-out]")) return
  try { window.localStorage.setItem(SIGNED_OUT, Date.now()) } catch {}
})
window.addEventListener("storage", ({ key }) => {
  if (key === SIGNED_OUT && person()) window.location.replace(meta("signed-in-as").dataset.signIn)
})

// The browser may show a page again on Back without asking the server: as it was
// left (persisted), or from its file store. It is hidden as it is left, or before
// it is drawn (_signed_in_script), also from a screen reader, until the server
// says that its person is still signed in.
window.addEventListener("pagehide", ({ persisted }) => {
  if (persisted) window.putAway()
})
window.addEventListener("pageshow", async ({ persisted }) => {
  if (persisted && await showAgain()) renewToken()
})
// Nor does Back put an address or a password that was typed back into the sign-in page.
window.addEventListener("pageshow", ({ persisted }) => {
  if (person() || !(persisted || performance.getEntriesByType("navigation")[0]?.type === "back_forward")) return
  for (const form of document.forms) form.reset()
})
showAgain()

async function showAgain() {
  if (!root.classList.contains("put-away")) return false

  const answer = await askServer()
  if (answer === null) sayUnknown()
  else if (answer !== "yes") window.location.reload()
  if (answer !== "yes") return false

  document.title = root.dataset.title
  delete root.dataset.title
  root.classList.remove("put-away")
  return true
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
// Without an answer the page stays, as it was in sight all along.
let asking = false
async function cameBack() {
  if (document.hidden || asking || !person() || root.classList.contains("put-away")) return
  if (document.querySelector(".signed-out-note")) return renewToken()

  asking = true
  const answer = await askServer()
  asking = false
  if (answer !== "no" || document.querySelector(".signed-out-note")) return
  window.putAway()
  window.location.reload()
}
window.addEventListener("focus", cameBack)
document.addEventListener("visibilitychange", cameBack)

function saySignedOut() {
  if (document.querySelector(".signed-out-note")) return
  const link = Object.assign(document.createElement("a"), { href: meta("signed-in-as").dataset.signIn, target: "_blank", className: "button", textContent: "Sign in" })
  say("signed-out-note", "You are signed out. Sign in again to go on; what you typed is still here.", link)
}

function sayUnknown() {
  const button = Object.assign(document.createElement("button"), { type: "button", className: "button button--primary", textContent: "Load the page again" })
  button.addEventListener("click", () => window.location.reload())
  say("put-away-note", "Could not check that you are still signed in. The page is hidden until that is known.", button)
}

function say(className, sentence, control) {
  const note = document.createElement("div")
  note.className = className
  note.setAttribute("role", "alert")
  const text = document.createElement("p")
  text.textContent = sentence
  note.append(text, control)
  // An open dialog takes every press; what is outside it takes none.
  const dialog = className === "signed-out-note" && [ ...document.querySelectorAll("dialog[open]") ].pop()
  ;(dialog || document.body).append(note)
}
