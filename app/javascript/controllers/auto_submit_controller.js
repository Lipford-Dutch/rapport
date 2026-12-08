import { Controller } from "@hotwired/stimulus"

// Submits its form as soon as a value is chosen: a file in the photo or logo
// menu (only when one was picked), or a stage in a deal's stage picker.
export default class extends Controller {
  // change->auto-submit#submit
  submit(event) {
    const files = event.target.files
    if (files && !files.length) return
    this.element.requestSubmit()
  }
}
