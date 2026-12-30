import { Controller } from "@hotwired/stimulus"

// Places a native popover beside the button that opens it. A popover is drawn
// in the browser's top layer, so no scrolling table or board column can clip
// it; the browser opens it, and closes it on Escape or a click outside.
// Wired on the [popover] element.
const GAP = 4
const EDGE = 8

export default class extends Controller {
  connect() {
    // Asked for before it opens, run once it is open and before it is painted.
    // The toggle event, which comes later, places it again for a page that is
    // not drawing frames. Until then the stylesheet keeps it hidden, so on a
    // busy page a quick second press or Tab does not land in it.
    this.onBeforeToggle = (event) => {
      if (event.newState !== "open") return
      delete this.element.dataset.placed
      requestAnimationFrame(() => this.place())
    }
    this.onToggle = (event) => {
      if (event.newState === "open") this.place()
    }
    this.onMove = () => this.place()
    this.element.addEventListener("beforetoggle", this.onBeforeToggle)
    this.element.addEventListener("toggle", this.onToggle)
    window.addEventListener("resize", this.onMove)
    // Capture: a board or table scrolling under it does not bubble.
    window.addEventListener("scroll", this.onMove, true)
    this.place() // It can have been opened before this ran.
  }

  disconnect() {
    this.element.removeEventListener("beforetoggle", this.onBeforeToggle)
    this.element.removeEventListener("toggle", this.onToggle)
    window.removeEventListener("resize", this.onMove)
    window.removeEventListener("scroll", this.onMove, true)
  }

  place() {
    if (!this.element.matches(":popover-open")) return
    const button = document.querySelector(`[popovertarget="${CSS.escape(this.element.id)}"]`)
    if (!button) return

    const anchor = button.getBoundingClientRect()
    const { width, height } = this.element.getBoundingClientRect()
    const below = anchor.bottom + GAP
    const above = anchor.top - GAP - height
    const top = below + height > window.innerHeight - EDGE && above >= EDGE ? above : below
    const left = Math.min(anchor.right - width, window.innerWidth - EDGE - width)
    this.element.style.top = `${Math.max(EDGE, Math.min(top, window.innerHeight - EDGE - height))}px`
    this.element.style.left = `${Math.max(EDGE, left)}px`
    this.element.dataset.placed = ""
  }
}
