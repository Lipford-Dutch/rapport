import { Controller } from "@hotwired/stimulus"

// Makes a whole table row open its record. The Name cell keeps a real <a>,
// so keyboard, screen-reader and right-click use stay native; this only adds
// the mouse convenience. Wired on a <table> or <tbody>; each row carries
// data-row-link-url and the class table__row--clickable.
const INTERACTIVE = "a, button, input, select, textarea, summary, label, [role='button']"

export default class extends Controller {
  connect() {
    this.onClick = (event) => this.open(event)
    this.element.addEventListener("click", this.onClick)
  }

  disconnect() {
    this.element.removeEventListener("click", this.onClick)
  }

  open(event) {
    if (event.defaultPrevented || event.button !== 0) return
    if (event.target.closest(INTERACTIVE)) return
    if ((window.getSelection()?.toString() || "").length > 0) return

    const row = event.target.closest("tr[data-row-link-url]")
    if (!row || !this.element.contains(row)) return
    const url = row.dataset.rowLinkUrl

    if (event.metaKey || event.ctrlKey) {
      window.open(url, "_blank", "noopener")
    } else if (window.Turbo && typeof window.Turbo.visit === "function") {
      window.Turbo.visit(url)
    } else {
      window.location.assign(url)
    }
  }
}
