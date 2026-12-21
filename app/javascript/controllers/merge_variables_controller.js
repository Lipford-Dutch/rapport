import { Controller } from "@hotwired/stimulus"

// The template form's list of merge variables: a click puts the variable at
// the cursor in the subject or the message, whichever had focus last (the
// message by default), and puts the cursor after it.
export default class extends Controller {
  static targets = ["field"]

  remember(event) {
    this.last = event.currentTarget
  }

  insert(event) {
    const field = this.last || this.fieldTargets[this.fieldTargets.length - 1]
    if (!field) return

    const token = event.params.token
    const start = field.selectionStart ?? field.value.length
    const end = field.selectionEnd ?? start
    field.setRangeText(token, start, end, "end")
    field.dispatchEvent(new Event("input", { bubbles: true }))
    field.focus()
  }
}
