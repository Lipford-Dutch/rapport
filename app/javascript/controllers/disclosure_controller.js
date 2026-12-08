import { Controller } from "@hotwired/stimulus"

// Remembers whether a <details> disclosure was left open or closed, per key,
// in localStorage. The server renders the default; a stored choice wins
// unless the disclosure must stay open (it holds the page being shown).
export default class extends Controller {
  static values = { key: String, keepOpen: Boolean }

  connect() {
    if (!this.keepOpenValue) {
      const stored = this.read()
      if (stored === "open") this.element.open = true
      if (stored === "closed") this.element.open = false
    }
    this.onToggle = () => this.write(this.element.open ? "open" : "closed")
    this.element.addEventListener("toggle", this.onToggle)
  }

  disconnect() {
    this.element.removeEventListener("toggle", this.onToggle)
  }

  storageKey() {
    return `rapport:disclosure:${this.keyValue}`
  }

  read() {
    try {
      return window.localStorage.getItem(this.storageKey())
    } catch {
      return null
    }
  }

  write(state) {
    try {
      window.localStorage.setItem(this.storageKey(), state)
    } catch {
      // Ignore storage errors in private browsing.
    }
  }
}
