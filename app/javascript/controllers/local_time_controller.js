import { Controller } from "@hotwired/stimulus"

// Progressive enhancement for <time data-controller="local-time">: the server
// renders the date and time in the app's zone; this rewrites the label in the
// browser's own zone ("Dec 8, 2026 · 2:29 AM") when that zone differs.
export default class extends Controller {
  connect() {
    const date = new Date(this.element.getAttribute("datetime"))
    if (Number.isNaN(date.getTime())) return

    const day = new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric", year: "numeric" }).format(date)
    const time = new Intl.DateTimeFormat("en-US", { hour: "numeric", minute: "2-digit", hour12: true }).format(date)
    const zone = new Intl.DateTimeFormat("en-US", { timeZoneName: "short" })
      .formatToParts(date).find((part) => part.type === "timeZoneName")?.value

    this.element.textContent = `${day} · ${time}`
    this.element.title = zone ? `${day} at ${time} ${zone}` : `${day} at ${time}`
  }
}
