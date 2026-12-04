import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "template"]

  add() {
    const fragment = this.templateTarget.content.cloneNode(true)
    this.listTarget.appendChild(fragment)
  }

  remove(event) {
    const row = event.currentTarget.closest("[data-filter-row]")
    if (row) row.remove()
  }
}
