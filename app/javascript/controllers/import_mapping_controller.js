import { Controller } from "@hotwired/stimulus"

// Keeps the sample-row preview and the duplicate-key marks in step with the
// column selects while a member maps a CSV file.
export default class extends Controller {
  static targets = ["select", "preview", "keyMark", "keyNote"]
  // keys: [field, words] pairs that can match existing records, in order.
  static values = { keys: Array, noun: String, plural: String }

  refresh() {
    const labels = JSON.parse(this.previewTarget.dataset.labels || "{}")
    const rows = []
    const chosen = new Set(this.selectTargets.map((select) => select.value))
    const keys = this.keysValue.filter(([field]) => chosen.has(field))

    this.selectTargets.forEach((select, index) => {
      const value = select.value
      this.keyMarkTargets[index].hidden = !keys.some(([field]) => field === value)
      if (value !== "skip") rows.push([labels[value] || value, select.dataset.sample || "None"])
    })

    this.previewTarget.replaceChildren(...rows.map(([label, sample]) => this.entry(label, sample)))
    // The same words as Rapport::Importer::Mapping#match_summary.
    this.keyNoteTarget.textContent = keys.length
      ? `Rows match existing ${this.pluralValue} by ${keys.map(([, words]) => words).join(", then by ")}; a match is updated and the rest are created.`
      : `No column can match existing ${this.pluralValue}, so every row creates a new ${this.nounValue}.`
  }

  entry(label, sample) {
    const wrapper = document.createElement("div")
    const term = document.createElement("dt")
    const detail = document.createElement("dd")
    term.textContent = label
    detail.textContent = sample
    wrapper.append(term, detail)
    return wrapper
  }
}
