import { Controller } from "@hotwired/stimulus"

// On a form for a new contact or company: when a field that could match an
// existing record is filled in, loads what it matches into a Turbo Frame. It
// only ever informs; the form saves either way.
export default class extends Controller {
  static targets = ["field", "frame"]
  static values = { url: String }

  connect() {
    this.check = this.check.bind(this)
    this.element.addEventListener("change", this.check)
  }

  disconnect() {
    this.element.removeEventListener("change", this.check)
  }

  check(event) {
    if (!this.fieldTargets.includes(event.target)) return

    const url = new URL(this.urlValue, window.location.origin)
    this.fieldTargets.forEach((field) => {
      // contact[email] is sent as email.
      const name = field.name.match(/\[(\w+)\]$/)
      if (name) url.searchParams.set(name[1], field.value)
    })
    this.frameTarget.src = url.pathname + url.search
  }
}
