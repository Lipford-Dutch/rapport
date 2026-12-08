import { Controller } from "@hotwired/stimulus"

// The activity composer's "Use template" picker. Choosing a template loads it,
// filled in for this record, into a Turbo Frame; Insert puts the text in the
// composer and picks the matching kind so it can be edited and logged.
export default class extends Controller {
  static targets = ["menu", "frame", "input"]

  // A template was chosen from the menu: close the menu, the frame loads it.
  choose() {
    if (this.hasMenuTarget) this.menuTarget.open = false
  }

  insert(event) {
    const preview = event.currentTarget.closest("[data-template-preview]")
    if (!preview || !this.hasInputTarget) return

    const body = preview.querySelector("[data-template-body]")?.textContent ?? ""
    const subject = preview.dataset.subject
    this.inputTarget.value = subject ? `Subject: ${subject}\n\n${body}` : body

    const kind = event.params.kind
    const radio = Array.from(this.element.querySelectorAll('input[type="radio"]'))
      .find((input) => input.value === kind)
    if (radio) radio.checked = true

    this.dismiss()
    this.inputTarget.focus()
    this.inputTarget.setSelectionRange(0, 0)
  }

  dismiss() {
    if (!this.hasFrameTarget) return
    this.frameTarget.removeAttribute("src")
    this.frameTarget.replaceChildren()
  }
}
