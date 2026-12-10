import { Controller } from "@hotwired/stimulus"

// A form that must not be sent twice by a second click: its button is disabled
// on the first, and says what data-disable-with gives it to say.
export default class extends Controller {
  // submit->submit-once#submit
  submit(event) {
    const button = this.element.querySelector("button[type=submit], input[type=submit]")
    if (!button) return
    if (button.disabled) {
      event.preventDefault()
      return
    }
    button.disabled = true
    if (button.dataset.disableWith) button.textContent = button.dataset.disableWith
  }
}
