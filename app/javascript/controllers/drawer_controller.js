import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["sidebar", "backdrop", "toggle"]

  open() {
    this.sidebarTarget.classList.add("is-open")
    this.backdropTarget.classList.add("is-open")
    if (this.hasToggleTarget) this.toggleTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    this.sidebarTarget.classList.remove("is-open")
    this.backdropTarget.classList.remove("is-open")
    if (this.hasToggleTarget) this.toggleTarget.setAttribute("aria-expanded", "false")
  }

  toggle() {
    if (this.sidebarTarget.classList.contains("is-open")) {
      this.close()
    } else {
      this.open()
    }
  }

  keydown(event) {
    if (event.key === "Escape") this.close()
  }
}
