import { Controller } from "@hotwired/stimulus"

// Shows the image chosen in a photo or logo field before the form is saved.
export default class extends Controller {
  static targets = ["current", "preview", "image"]

  disconnect() {
    this.revoke()
  }

  // change->avatar-preview#show
  show(event) {
    const file = event.target.files?.[0]
    this.revoke()
    if (!file) {
      this.previewTarget.hidden = true
      this.currentTarget.hidden = false
      return
    }
    this.url = URL.createObjectURL(file)
    this.imageTarget.src = this.url
    this.previewTarget.hidden = false
    this.currentTarget.hidden = true
  }

  revoke() {
    if (this.url) URL.revokeObjectURL(this.url)
    this.url = null
  }
}
