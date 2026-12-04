import { Controller } from "@hotwired/stimulus"

// Keeps the sample-row preview and the duplicate-key marks in step with the
// column selects while a member maps a CSV file.
export default class extends Controller {
  static targets = ["select", "preview", "keyMark", "keyNote"]

  refresh() {
    const labels = JSON.parse(this.previewTarget.dataset.labels || "{}")
    const rows = []
    let keyHeader = null

    this.selectTargets.forEach((select, index) => {
      const value = select.value
      this.keyMarkTargets[index].hidden = value !== "external_id"
      if (value === "external_id") keyHeader = select.dataset.header
      if (value !== "skip") rows.push([labels[value] || value, select.dataset.sample || "None"])
    })

    this.previewTarget.replaceChildren(...rows.map(([label, sample]) => this.entry(label, sample)))
    this.keyNoteTarget.textContent = keyHeader
      ? `Rows match existing records by ${keyHeader}; a match is updated.`
      : "No column is the External ID, so every row creates a new record."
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
