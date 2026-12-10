import { Controller } from "@hotwired/stimulus"

// A datetime-local field whose form submits the moment it means in the
// browser's own zone (ISO 8601 UTC), as times on a timeline are shown. Without
// JavaScript the server reads the field in the app's zone.
export default class extends Controller {
  static values = { at: String }

  connect() {
    if (this.hasAtValue && this.atValue) this.element.value = this.local(new Date(this.atValue))
    this.form = this.element.form
    this.onFormData = ({ formData }) => {
      const date = new Date(this.element.value)
      if (!Number.isNaN(date.getTime())) formData.set(this.element.name, date.toISOString())
    }
    this.form?.addEventListener("formdata", this.onFormData)
  }

  disconnect() {
    this.form?.removeEventListener("formdata", this.onFormData)
  }

  local(date) {
    const two = (n) => String(n).padStart(2, "0")
    return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}T${two(date.getHours())}:${two(date.getMinutes())}`
  }
}
