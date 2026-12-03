import { Controller } from "@hotwired/stimulus"

const STORAGE_KEY = "rapport:theme"
const VALID_THEMES = ["light", "dark", "system"]

export default class extends Controller {
  static targets = ["option"]

  connect() {
    this.apply(this.storedTheme())
  }

  select(event) {
    const theme = event.currentTarget.dataset.themeValue
    if (!VALID_THEMES.includes(theme)) return

    try {
      window.localStorage.setItem(STORAGE_KEY, theme)
    } catch {
      // Ignore storage errors in private browsing.
    }
    this.apply(theme)
  }

  storedTheme() {
    try {
      const value = window.localStorage.getItem(STORAGE_KEY)
      return VALID_THEMES.includes(value) ? value : "system"
    } catch {
      return "system"
    }
  }

  apply(theme) {
    if (theme === "system") {
      document.documentElement.removeAttribute("data-theme")
    } else {
      document.documentElement.setAttribute("data-theme", theme)
    }

    this.optionTargets.forEach((button) => {
      button.setAttribute("aria-pressed", String(button.dataset.themeValue === theme))
    })
  }
}
