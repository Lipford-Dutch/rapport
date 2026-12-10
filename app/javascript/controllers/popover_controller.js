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
    this.onBeforeToggle = (event) => {
      if (event.newState === "open") requestAnimationFrame(() => this.place())
    }
    this.onMove = () => this.place()
    this.element.addEventListener("beforetoggle", this.onBeforeToggle)
    window.addEventListener("resize", this.onMove)
    // Capture: a board or table scrolling under it does not bubble.
    window.addEventListener("scroll", this.onMove, true)
  }

  disconnect() {
    this.element.removeEventListener("beforetoggle", this.onBeforeToggle)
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
  }
}
