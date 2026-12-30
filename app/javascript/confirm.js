import { Turbo } from "@hotwired/turbo-rails"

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
      if (current !== dialog) shieldPage()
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
// Whether a press is ignored is decided once, as it begins, for all of it.
const root = document.documentElement
const letThrough = new Map() // By key, or by the pointer's id.
let pointer = null // The last one that pressed: mouse events do not name theirs.
let shieldTimer = null
const ENDS = ["click", "auxclick", "pointercancel", "keyup"]

function shieldPage() {
  // A key still down was meant for the question.
  for (const press of letThrough.keys()) if (typeof press === "string") letThrough.set(press, false)
  root.classList.add("just-answered")
  waitAgain()
}

function waitAgain() {
  window.clearTimeout(shieldTimer)
  shieldTimer = window.setTimeout(() => root.classList.remove("just-answered"), DOUBLE_CLICK)
}

function pressOf(event) {
  if (event.type.startsWith("key")) return event.key === "Enter" || event.key === " " ? event.key : null
  if (event.type.startsWith("pointer")) return event.pointerId
  // A click has no pointer when a key or a script made it.
  return event.isTrusted && event.detail > 0 ? pointer : null
}

function mayBegin(event) {
  if (!root.classList.contains("just-answered")) return true
  if (event.key === "Enter") return false
  // One list for both: shell.css takes the pointer from everything else.
  return window.getComputedStyle(event.target).pointerEvents !== "none"
}

function guard(event) {
  if (event.type === "pointerdown") pointer = event.pointerId
  const press = pressOf(event)
  if (press === null) return

  const begins = event.type === "pointerdown" || (event.type === "keydown" && !event.repeat)
  if (begins || !letThrough.has(press)) {
    letThrough.set(press, mayBegin(event))
    if (!letThrough.get(press)) waitAgain()
  }
  if (!letThrough.get(press)) {
    event.preventDefault()
    event.stopImmediatePropagation()
  }
  if (ENDS.includes(event.type)) letThrough.delete(press)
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
