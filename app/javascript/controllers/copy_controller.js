import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["source", "label"]

  async copy() {
    const text = this.sourceTarget.textContent.trim()
    try {
      await navigator.clipboard.writeText(text)
    } catch {
      const area = document.createElement("textarea")
      area.value = text
      document.body.appendChild(area)
      area.select()
      document.execCommand("copy")
      area.remove()
    }
    if (this.hasLabelTarget) {
      const prev = this.labelTarget.textContent
      this.labelTarget.textContent = "Copied"
      setTimeout(() => { this.labelTarget.textContent = prev }, 1500)
    }
  }
}
