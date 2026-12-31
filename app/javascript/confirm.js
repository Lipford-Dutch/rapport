import { Turbo } from "@hotwired/turbo-rails"
import { isStrayPress } from "double_press"

// Asks a yes or no question inside the page, for every data-turbo-confirm. Not
// window.confirm: the desktop app's web view on a Mac answers that "no" without
// showing it.
//
// Only a press of OK means yes. Cancel, Escape, a click outside, a second
// question while one is open and a page that goes away all mean no. Focus
// starts on Cancel, so pressing Enter again cannot say yes.
let current = null

export function ask(question, opener) {
  if (current?.isConnected) return Promise.resolve(false)

  return new Promise((resolve) => {
    const dialog = current = build(question)
    const no = dialog.querySelector("[data-answer=no]")
    const yes = dialog.querySelector("[data-answer=yes]")
    const refuse = () => finish(false)

    function finish(answer) {
      if (current !== dialog) return
      current = null
      PAGE_LEAVES.forEach((name) => document.removeEventListener(name, refuse))
      dialog.close()
      dialog.remove()
      opener.focus()
      // A button that is gone is no longer what the person said yes to.
      resolve(answer && opener.isConnected)
    }

    PAGE_LEAVES.forEach((name) => document.addEventListener(name, refuse))
    dialog.addEventListener("close", refuse) // Escape
    dialog.addEventListener("click", (event) => {
      event.stopPropagation() // Menus close on a click elsewhere in the page.
      if (event.target === yes) finish(true)
      else if (event.target === no) finish(false)
      // The second press of a double click may land outside.
      else if (event.detail < 2 && outside(dialog, event)) finish(false)
      if (current !== dialog) shieldPage(event.timeStamp)
    })
    dialog.addEventListener("keydown", (event) => {
      event.stopPropagation() // Page shortcuts and menus listen for keys too.
      // The Enter that asked, still held down, answers nothing.
      if (event.key === "Enter" && event.repeat) event.preventDefault()
    })

    // An open dialog closes any popover it is not inside.
    const home = opener.closest("[popover]") || document.body
    home.append(dialog)
    dialog.showModal()
    no.focus()
    // The second press of a double click may land on OK.
    window.setTimeout(() => { yes.disabled = false }, DOUBLE_CLICK)
  })
}

const DOUBLE_CLICK = 500
const PAGE_LEAVES = ["turbo:before-cache", "turbo:before-render"]

// The press that answers must not also press something in the page: not as the
// second press of a double click, nor as a key held down or pressed twice. For
// half a second after an answer the page ignores presses of a pointer, Enter
// and Space, and each ignored one starts the wait again. Let through are only
// the text fields listed in shell.css: a press there places the cursor, and
// Space types a space. Enter could send their form.
//
// At any other time only the second press of a double click may be ignored
// (double_press.js).
//
// Whether a press is ignored is decided once, as it begins, for all of it.
//
// A pointer's press belongs to the question that was open as it began, or to the
// page if none was. If a different question, or none, is open when the pointer
// goes up, it is still heard going up but makes no click.
//
// Known and accepted: a press without a pointer, such as an access key's or a
// screen reader's, counts as a new one and goes through; and with a listed text
// field behind Cancel, the second click of a double click puts the cursor there.
const root = document.documentElement
const presses = new Map() // By key, or by the pointer's id: { letThrough, question }
let pointer = null // The last one that went down or up: mouse events do not name theirs.
let shieldTimer = null
const ENDS = ["click", "auxclick", "pointercancel", "keyup"]
const RELEASES = ["pointerup", "mouseup", "pointercancel"]

// One can also leave the page without closing, when what holds it is replaced.
function openQuestion() {
  return current?.isConnected && current.open ? current : null
}

function shieldPage(time) {
  // A key still down was meant for the question.
  for (const [id, press] of presses) if (typeof id === "string") press.letThrough = false
  root.classList.add("just-answered")
  waitAgain(time)
}

window.earlyPresses?.abort() // Take over from shared/_press_script, including its deadline.

function waitAgain(time) {
  if (root.classList.contains("just-answered")) window.pressUntil = time + DOUBLE_CLICK
  window.clearTimeout(window.pressTimer) // Of shared/_press_script.
  window.clearTimeout(shieldTimer)
  shieldTimer = window.setTimeout(() => root.classList.remove("just-answered"), DOUBLE_CLICK)
}

function pressOf(event) {
  if (event.type.startsWith("key")) return event.key === "Enter" || event.key === " " ? event.key : null
  if (event.type.startsWith("pointer")) return event.pointerId
  // A click has no pointer when a key or a script made it.
  return event.isTrusted && event.detail > 0 ? pointer : null
}

function mayBegin(event, stray) {
  // A tap can wait in the browser's queue until after the timer has run.
  if (event.type === "pointerdown" && event.pointerType === "touch" && event.timeStamp < window.pressUntil &&
      !root.classList.contains("just-answered")) {
    root.classList.add("just-answered")
    return false
  }
  if (!root.classList.contains("just-answered")) return !stray
  if (event.key === "Enter") return false
  // One list for both: shell.css takes the pointer from everything else.
  return window.getComputedStyle(event.target).pointerEvents !== "none"
}

// The note over a hidden page (signed_in.js) takes a first press at once: it only
// loads the page. The press still counts for the page that comes.
function guard(event) {
  const stray = (event.type === "pointerdown" || event.type === "keydown") && isStrayPress(event)
  if (root.classList.contains("put-away")) return
  if (event.type === "pointerdown" || event.type === "pointerup") pointer = event.pointerId
  const id = pressOf(event)
  if (id === null) return

  const begins = event.type === "pointerdown" || (event.type === "keydown" && !event.repeat)
  if (begins || !presses.has(id)) {
    const letThrough = mayBegin(event, stray)
    presses.set(id, { letThrough, question: openQuestion() })
    if (!letThrough) waitAgain(event.timeStamp)
  }
  if (stray && event.repeat) presses.get(id).letThrough = false
  const { letThrough, question } = presses.get(id)
  const elsewhere = typeof id === "number" && question !== openQuestion() && !RELEASES.includes(event.type)
  if (!letThrough || elsewhere) {
    event.preventDefault()
    event.stopImmediatePropagation()
  }
  if (ENDS.includes(event.type)) presses.delete(id)
}

for (const type of ["pointerdown", "mousedown", "pointerup", "mouseup", "keydown", ...ENDS]) {
  window.addEventListener(type, guard, true)
}

function build(question) {
  const dialog = document.createElement("dialog")
  dialog.className = "confirm-dialog"
  dialog.tabIndex = -1 // Keeps the keys here after a click on the question.
  dialog.setAttribute("aria-labelledby", "confirm-dialog-question")
  dialog.innerHTML = `
    <p class="confirm-dialog__question" id="confirm-dialog-question"></p>
    <div class="confirm-dialog__actions">
      <button type="button" class="button" data-answer="no">Cancel</button>
      <button type="button" class="button button--primary" data-answer="yes" disabled>OK</button>
    </div>`
  dialog.querySelector("p").textContent = question
  return dialog
}

// A click on the backdrop has the dialog as its target, as one on its edge does.
function outside(dialog, { clientX, clientY }) {
  const box = dialog.getBoundingClientRect()
  return clientX < box.left || clientX > box.right || clientY < box.top || clientY > box.bottom
}

Turbo.config.forms.confirm = (question, form, submitter) => ask(question, submitter || form)
