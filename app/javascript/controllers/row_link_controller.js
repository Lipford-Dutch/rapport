import { Controller } from "@hotwired/stimulus"

// Makes a whole table row (or a board card) open its record. The name keeps a
// real <a>, so keyboard, screen-reader and right-click use stay native; this
// only adds the mouse convenience. Wired on a <table>, <tbody> or the board;
// each row or card carries data-row-link-url. Clicks on controls, menus and
// forms inside it are left alone.
const INTERACTIVE = "a, button, input, select, textarea, summary, label, details, form, [popover], [role='button']"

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
    if ((window.getSelection()?.toString() || "").length > 0) return

    const row = event.target.closest("[data-row-link-url]")
    if (!row || !this.element.contains(row)) return
    const control = event.target.closest(INTERACTIVE)
    if (control && row.contains(control)) return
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
