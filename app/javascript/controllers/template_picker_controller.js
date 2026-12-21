import { Controller } from "@hotwired/stimulus"

// The activity composer's "Use template" picker. Templates of the kind chosen
// in the composer come first, the rest under "Other templates", and a search
// box narrows them by name. Choosing a template loads it, filled in for this
// record, into a Turbo Frame; Insert puts the text in the composer and picks
// the matching kind so it can be edited and logged. After Open in Mail or
// Open in SMS, "Log this message" logs the text as a Message in one click.
export default class extends Controller {
  static targets = ["menu", "frame", "input", "matching", "others", "othersHeading", "choice", "search", "none"]

  connect() {
    this.onKind = (event) => {
      if (event.target.matches('input[type="radio"]')) this.sort()
    }
    this.element.addEventListener("change", this.onKind)
  }

  disconnect() {
    this.element.removeEventListener("change", this.onKind)
  }

  // Moves the templates of the chosen kind to the top group.
  sort() {
    if (!this.hasMatchingTarget) return
    const kind = this.element.querySelector('input[type="radio"]:checked')?.value
    // In their first order (by kind, then name) within each group.
    this.order ||= this.choiceTargets
    this.order.forEach((choice) => {
      const group = choice.dataset.kind === kind ? this.matchingTarget : this.othersTarget
      group.appendChild(choice)
    })
    this.refresh()
  }

  search() {
    const query = this.searchTarget.value.trim().toLowerCase()
    this.choiceTargets.forEach((choice) => {
      choice.hidden = query !== "" && !choice.dataset.name.includes(query)
    })
    this.refresh()
  }

  // Enter in the search box must not submit the composer.
  ignore(event) {
    event.preventDefault()
  }

  refresh() {
    const shown = (group) => this.choiceTargets.some((c) => c.parentElement === group && !c.hidden)
    const matching = shown(this.matchingTarget)
    const others = shown(this.othersTarget)
    this.matchingTarget.hidden = !matching
    this.othersTarget.hidden = !others
    this.othersHeadingTarget.hidden = !matching
    this.noneTarget.hidden = matching || others
  }

  // A template was chosen from the menu: close the menu, the frame loads it.
  choose() {
    if (this.hasMenuTarget) this.menuTarget.open = false
  }

  insert(event) {
    if (!this.fill(event.currentTarget, event.params.kind)) return

    this.dismiss()
    this.inputTarget.focus()
    this.inputTarget.setSelectionRange(0, 0)
  }

  // Mail or Messages was opened with the text: offer to log it.
  offerLog(event) {
    const button = event.currentTarget.closest("[data-template-preview]")?.querySelector("[data-template-log]")
    if (button) button.hidden = false
  }

  // Logs the filled-in text as a Message through the composer's own form.
  log(event) {
    if (!this.fill(event.currentTarget, "message")) return

    event.currentTarget.disabled = true
    this.element.requestSubmit()
  }

  // Puts a preview's subject and body in the composer and picks the kind.
  fill(source, kind) {
    const preview = source.closest("[data-template-preview]")
    if (!preview || !this.hasInputTarget) return false

    const body = preview.querySelector("[data-template-body]")?.textContent ?? ""
    const subject = preview.dataset.subject
    this.inputTarget.value = subject ? `Subject: ${subject}\n\n${body}` : body

    const radio = Array.from(this.element.querySelectorAll('input[type="radio"]'))
      .find((input) => input.value === kind)
    if (radio) radio.checked = true
    this.sort()
    return true
  }

  dismiss() {
    if (!this.hasFrameTarget) return
    this.frameTarget.removeAttribute("src")
    this.frameTarget.replaceChildren()
  }
}
