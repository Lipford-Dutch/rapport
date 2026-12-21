import { Controller } from "@hotwired/stimulus"

// Below 960px the settings sections are one row of tabs that scrolls sideways:
// bring the current one into view, without moving the page.
export default class extends Controller {
  connect() {
    const current = this.element.querySelector("[aria-current='page']")
    if (!current || this.element.scrollWidth <= this.element.clientWidth) return
    this.element.scrollLeft = current.offsetLeft - (this.element.clientWidth - current.offsetWidth) / 2
  }
}
