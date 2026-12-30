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
// second press of a double click, nor as a key held down or pressed twice.
// While shielded the page takes no pointer (shell.css), and no Enter or Space.
// Each further press starts the wait again.
const root = document.documentElement
let shieldTimer = null
let keyStillDown = false

function shieldPage() {
  keyStillDown = true
  root.classList.add("just-answered")
  window.clearTimeout(shieldTimer)
  shieldTimer = window.setTimeout(() => root.classList.remove("just-answered"), DOUBLE_CLICK)
}

function shielded() { return root.classList.contains("just-answered") }

window.addEventListener("pointerdown", () => { if (shielded()) shieldPage() }, true)
window.addEventListener("keydown", (event) => {
  if (event.key !== "Enter" && event.key !== " ") return
  if (!event.repeat) keyStillDown = false
  if (!shielded() && !keyStillDown) return
  event.preventDefault()
  event.stopImmediatePropagation()
  if (shielded()) shieldPage()
}, true)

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
