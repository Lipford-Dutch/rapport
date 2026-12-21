import { Controller } from "@hotwired/stimulus"

// Narrows a list in the page as you type or pick a kind: each item carries its
// searchable text in data-list-filter-text and its kind in data-list-filter-kind.
// Without JavaScript the whole list shows.
export default class extends Controller {
  static targets = ["query", "kind", "item", "empty", "count"]

  connect() {
    this.filter()
  }

  filter() {
    const words = this.queryTarget.value.toLowerCase().split(/\s+/).filter(Boolean)
    const kind = this.hasKindTarget ? this.kindTarget.value : ""
    let shown = 0
    this.itemTargets.forEach((item) => {
      const text = (item.dataset.listFilterText || "").toLowerCase()
      const match = (!kind || item.dataset.listFilterKind === kind) && words.every((word) => text.includes(word))
      item.hidden = !match
      if (match) shown += 1
    })
    if (this.hasEmptyTarget) this.emptyTarget.hidden = shown > 0
    if (this.hasCountTarget) this.countTarget.textContent = this.countText(shown)
  }

  countText(shown) {
    const total = this.itemTargets.length
    const noun = this.countTarget.dataset.noun || "item"
    const plural = (n) => `${n} ${noun}${n === 1 ? "" : "s"}`
    return shown === total ? plural(total) : `${shown} of ${plural(total)}`
  }
}
