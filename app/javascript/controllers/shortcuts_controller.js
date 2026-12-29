import { Controller } from "@hotwired/stimulus"

// Global keyboard shortcuts (c, g c, g o, and keys added by later milestones).
// "?" opens the list of them (#shortcuts-dialog, shared/_shortcuts_dialog).
// Each page's routes are in data-shortcut-routes on <body>: a JSON object
// mapping key sequences ("c", "g c", "g o") to paths, read at key time.
// "/" and Ctrl K (Cmd K) fire shortcuts:search on the current <body>, which
// opens the search dialog.
//
// Turbo swaps <body> on every visit, so this controller disconnects and
// reconnects each time. The window listener is therefore installed once and
// kept, so no key is lost in the gap while the new <body> connects.
let installed = false
let prefix = null
let prefixTimer = null

export default class extends Controller {
  connect() {
    if (installed) return
    installed = true
    window.addEventListener("keydown", (event) => this.handleKeydown(event))
  }

  routes() {
    try {
      return JSON.parse(document.body.dataset.shortcutRoutes || "{}")
    } catch {
      return {}
    }
  }

  handleKeydown(event) {
    if (event.defaultPrevented) return
    if (this.searchChord(event)) {
      event.preventDefault()
      this.openSearch()
      return
    }
    if (event.ctrlKey || event.metaKey || event.altKey) return
    if (this.typingInField(event.target)) return

    if (event.key === "/" && !prefix) {
      event.preventDefault()
      this.openSearch()
      return
    }

    if (event.key === "?" && !prefix) {
      event.preventDefault()
      this.openHelp()
      return
    }

    const key = event.key.toLowerCase()
    const routes = this.routes()

    if (prefix) {
      const chord = `${prefix} ${key}`
      this.clearPrefix()
      if (routes[chord]) {
        event.preventDefault()
        window.Turbo.visit(routes[chord])
      }
      return
    }

    if (this.hasPrefix(key, routes)) {
      prefix = key
      prefixTimer = window.setTimeout(() => this.clearPrefix(), 800)
      return
    }

    if (routes[key]) {
      event.preventDefault()
      window.Turbo.visit(routes[key])
    }
  }

  searchChord(event) {
    return (event.ctrlKey || event.metaKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "k"
  }

  // Dispatched on the live <body>: this listener outlives the controller that installed it.
  openSearch() {
    document.body.dispatchEvent(new CustomEvent("shortcuts:search", { bubbles: true }))
  }

  openHelp() {
    const dialog = document.getElementById("shortcuts-dialog")
    if (dialog && !dialog.open && !document.querySelector("dialog[open]")) dialog.showModal()
  }

  hasPrefix(key, routes) {
    const start = `${key} `
    return Object.keys(routes).some((seq) => seq.startsWith(start))
  }

  clearPrefix() {
    prefix = null
    if (prefixTimer) {
      window.clearTimeout(prefixTimer)
      prefixTimer = null
    }
  }

  typingInField(target) {
    if (!target) return false
    if (target.isContentEditable) return true
    const tag = target.tagName
    return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT"
  }
}
