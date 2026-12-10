import { Controller } from "@hotwired/stimulus"

// The sidebar as a slide-over drawer below 960px. Closed, it is inert, so no
// off-screen link takes focus; open, the page behind it is inert instead, so
// focus stays in the drawer until Escape or the backdrop closes it.
export default class extends Controller {
  static targets = ["sidebar", "backdrop", "toggle", "page"]

  connect() {
    this.narrow = window.matchMedia("(max-width: 960px)")
    this.onChange = () => this.close()
    this.narrow.addEventListener("change", this.onChange)
    this.show(false)
  }

  disconnect() {
    this.narrow.removeEventListener("change", this.onChange)
  }

  open() {
    this.show(true)
    this.sidebarTarget.querySelector("a, button")?.focus()
  }

  close() {
    const wasOpen = this.isOpen
    this.show(false)
    if (wasOpen && this.hasToggleTarget) this.toggleTarget.focus()
  }

  toggle() {
    this.isOpen ? this.close() : this.open()
  }

  keydown(event) {
    if (event.key === "Escape" && this.isOpen) this.close()
  }

  get isOpen() {
    return this.sidebarTarget.classList.contains("is-open")
  }

  show(open) {
    this.sidebarTarget.classList.toggle("is-open", open)
    this.backdropTarget.classList.toggle("is-open", open)
    this.sidebarTarget.inert = this.narrow.matches && !open
    this.pageTargets.forEach((element) => { element.inert = open })
    if (this.hasToggleTarget) this.toggleTarget.setAttribute("aria-expanded", String(open))
  }
}
