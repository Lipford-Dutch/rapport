import { Controller } from "@hotwired/stimulus"

// Submits its form as soon as a file is chosen (the photo or logo menu).
export default class extends Controller {
  // change->auto-submit#submit
  submit(event) {
    if (event.target.files?.length) this.element.requestSubmit()
  }
}
