import { Controller } from "@hotwired/stimulus"

// The global search dialog: opens from the sidebar trigger or a shortcut,
// loads results into a Turbo Frame as you type, and moves through them with
// the arrow keys. Without JavaScript the trigger is a link to /search.
export default class extends Controller {
  static targets = ["dialog", "input", "frame", "option"]
  static values = { url: String, delay: { type: Number, default: 200 } }

  disconnect() {
    window.clearTimeout(this.timer)
  }

  open(event) {
    if (!this.hasDialogTarget) return
    event?.preventDefault()
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  close() {
    if (this.hasDialogTarget && this.dialogTarget.open) this.dialogTarget.close()
  }

  // A click on the backdrop (the dialog element itself) closes it.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  queue() {
    window.clearTimeout(this.timer)
    this.timer = window.setTimeout(() => this.load(), this.delayValue)
  }

  load() {
    const query = this.inputTarget.value.trim()
    const url = new URL(this.urlValue, window.location.origin)
    if (query) url.searchParams.set("q", query)
    this.frameTarget.src = url.toString()
  }

  navigate(event) {
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return
    const options = this.optionTargets
    if (options.length === 0) return

    event.preventDefault()
    const index = options.indexOf(document.activeElement)
    if (event.key === "ArrowDown") {
      options[index < 0 ? 0 : Math.min(index + 1, options.length - 1)].focus()
    } else if (index <= 0) {
      this.inputTarget.focus()
    } else {
      options[index - 1].focus()
    }
  }
}
