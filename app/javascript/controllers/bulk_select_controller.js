import { Controller } from "@hotwired/stimulus"

// Picks rows on a list for one change to all of them. The bar stays hidden
// until a row is picked; the header box picks every row on the page; the
// action chosen shows only the field it needs (a tag, an owner, a stage), and
// the others are disabled so they are not sent. Archiving asks first.
export default class extends Controller {
  static targets = ["bar", "count", "row", "all", "action", "option"]
  static values = { singular: String, plural: String }

  connect() {
    this.update()
    this.choose()
  }

  update() {
    const picked = this.pickedRows().length
    const total = this.rowTargets.length
    this.barTarget.hidden = picked === 0
    this.countTarget.textContent = `${picked} ${picked === 1 ? this.singularValue : this.pluralValue} selected`
    if (this.hasAllTarget) {
      this.allTarget.checked = total > 0 && picked === total
      this.allTarget.indeterminate = picked > 0 && picked < total
    }
    this.rowTargets.forEach((box) => {
      const row = box.closest("tr")
      if (row) row.setAttribute("aria-selected", box.checked ? "true" : "false")
    })
  }

  toggleAll() {
    const checked = this.allTarget.checked
    this.rowTargets.forEach((box) => { box.checked = checked })
    this.update()
  }

  clear() {
    this.rowTargets.forEach((box) => { box.checked = false })
    this.update()
  }

  choose() {
    const action = this.actionTarget.value
    this.optionTargets.forEach((field) => {
      const wanted = (field.dataset.for || "").split(" ").includes(action)
      field.hidden = !wanted
      field.disabled = !wanted
      field.required = wanted && field.tagName === "INPUT"
    })
  }

  // Turbo asks the question before it sends the form.
  submit(event) {
    const picked = this.pickedRows().length
    if (picked === 0) event.preventDefault()

    const noun = picked === 1 ? this.singularValue : this.pluralValue
    if (this.actionTarget.value === "archive") {
      this.barTarget.dataset.turboConfirm = `Archive ${picked} ${noun}? They can be restored from the Archived list.`
    } else {
      delete this.barTarget.dataset.turboConfirm
    }
  }

  pickedRows() {
    return this.rowTargets.filter((box) => box.checked)
  }
}
