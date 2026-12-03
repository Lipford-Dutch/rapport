import { Controller } from "@hotwired/stimulus"

// Global keyboard shortcuts (c, g c, g o, and keys added by later milestones).
// Routes are passed via data-shortcuts-routes-value as a JSON object mapping
// key sequences ("c", "g c", "g o") to paths.
export default class extends Controller {
  static values = {
    routes: Object
  }

  connect() {
    this.prefix = null
    this.prefixTimer = null
    this.boundHandleKeydown = this.handleKeydown.bind(this)
    window.addEventListener("keydown", this.boundHandleKeydown)
  }

  disconnect() {
    window.removeEventListener("keydown", this.boundHandleKeydown)
    this.clearPrefix()
  }

  handleKeydown(event) {
    if (event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey) return
    if (this.typingInField(event.target)) return

    const key = event.key.toLowerCase()
    const routes = this.routesValue || {}

    if (this.prefix) {
      const chord = `${this.prefix} ${key}`
      this.clearPrefix()
      if (routes[chord]) {
        event.preventDefault()
        this.visit(routes[chord])
      }
      return
    }

    if (this.hasPrefix(key, routes)) {
      this.prefix = key
      this.prefixTimer = window.setTimeout(() => this.clearPrefix(), 800)
      return
    }

    if (routes[key]) {
      event.preventDefault()
      this.visit(routes[key])
    }
  }

  hasPrefix(key, routes) {
    const start = `${key} `
    return Object.keys(routes).some((seq) => seq.startsWith(start))
  }

  clearPrefix() {
    this.prefix = null
    if (this.prefixTimer) {
      window.clearTimeout(this.prefixTimer)
      this.prefixTimer = null
    }
  }

  typingInField(target) {
    if (!target) return false
    if (target.isContentEditable) return true
    const tag = target.tagName
    return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT"
  }

  visit(url) {
    if (window.Turbo && typeof window.Turbo.visit === "function") {
      window.Turbo.visit(url)
    } else {
      window.location.assign(url)
    }
  }
}
