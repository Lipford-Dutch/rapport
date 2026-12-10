import { Controller } from "@hotwired/stimulus"

// Folds a record's details below 960px, where they sit above the workspace.
// The CSS shows them always on a wider screen, whatever this says.
export default class extends Controller {
  static targets = ["toggle"]

  toggle() {
    const open = this.element.classList.toggle("is-open")
    this.toggleTarget.setAttribute("aria-expanded", String(open))
  }
}
