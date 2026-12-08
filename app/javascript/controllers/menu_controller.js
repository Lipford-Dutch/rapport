import { Controller } from "@hotwired/stimulus"

// Closes open <details class="menu"> disclosures. Wired once on <body>:
// a click outside a menu closes it, opening a menu closes any other, and
// Escape closes the open menu and returns focus to its summary.
export default class extends Controller {
  connect() {
    this.onToggle = (event) => this.toggled(event)
    this.element.addEventListener("toggle", this.onToggle, true)
  }

  disconnect() {
    this.element.removeEventListener("toggle", this.onToggle, true)
  }

  // click@document->menu#clickOutside
  clickOutside(event) {
    this.openMenus().forEach((menu) => {
      if (!menu.contains(event.target)) menu.open = false
    })
  }

  // keydown.esc@window->menu#escape
  escape(event) {
    const open = this.openMenus()
    if (open.length === 0) return
    const focused = open.find((menu) => menu.contains(document.activeElement))
    open.forEach((menu) => { menu.open = false })
    if (focused) focused.querySelector(":scope > summary")?.focus()
    event.preventDefault()
  }

  // toggle does not bubble, so it is caught in the capture phase.
  toggled(event) {
    const menu = event.target
    if (!(menu instanceof HTMLDetailsElement) || !menu.matches(".menu") || !menu.open) return
    this.openMenus().forEach((other) => {
      if (other !== menu && !other.contains(menu)) other.open = false
    })
    // A menu low in the scrolling sidebar would open out of sight.
    if (menu.closest(".sidebar__scroll")) {
      menu.querySelector(".menu__list, .menu__panel")?.scrollIntoView({ block: "nearest" })
    }
  }

  openMenus() {
    return Array.from(this.element.querySelectorAll("details.menu[open]"))
  }
}
