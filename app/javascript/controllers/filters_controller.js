import { Controller } from "@hotwired/stimulus"

const VALUELESS_OPS = new Set(["is_empty", "is_present"])
const OP_LABELS = {
  eq: "is",
  not_eq: "is not",
  contains: "contains",
  gt: "is greater than",
  lt: "is less than",
  is_empty: "is empty",
  is_present: "is present"
}
const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}$/

export default class extends Controller {
  static targets = ["list", "template", "columns"]
  static values = { schema: { type: Object, default: {} } }

  connect() {
    this.element.querySelectorAll("[data-filter-row]").forEach((row) => {
      this.syncRow(row, { preserveValue: true })
    })
  }

  add() {
    const fragment = this.templateTarget.content.cloneNode(true)
    this.listTarget.appendChild(fragment)
    const rows = this.listTarget.querySelectorAll("[data-filter-row]")
    const added = rows[rows.length - 1]
    if (added) {
      const uid = `filter_value_${Math.random().toString(36).slice(2, 10)}`
      const label = added.querySelector("[data-filter-value-label]")
      const input = added.querySelector("[data-filter-value-input]")
      if (label) label.htmlFor = uid
      if (input) input.id = uid
      this.syncRow(added, { preserveValue: false })
    }
  }

  remove(event) {
    const row = event.currentTarget.closest("[data-filter-row]")
    if (row) row.remove()
  }

  fieldChanged(event) {
    const row = event.currentTarget.closest("[data-filter-row]")
    if (!row) return
    this.clearError(row)
    this.syncRow(row, { preserveValue: false })
  }

  opChanged(event) {
    const row = event.currentTarget.closest("[data-filter-row]")
    if (!row) return
    this.clearError(row)
    this.syncValueControl(row, { preserveValue: true })
  }

  resetColumns(event) {
    const defaults = new Set(JSON.parse(event.currentTarget.dataset.defaults || "[]"))
    const container = this.hasColumnsTarget ? this.columnsTarget : this.element
    container.querySelectorAll('input[type="checkbox"][name="saved_view[columns][]"]').forEach((box) => {
      if (!box.disabled) box.checked = defaults.has(box.value)
    })
  }

  syncRow(row, { preserveValue }) {
    const fieldSelect = row.querySelector("[data-filter-field]")
    const opSelect = row.querySelector("[data-filter-op]")
    if (!fieldSelect || !opSelect) return

    const spec = this.schemaValue[fieldSelect.value]
    if (!spec) {
      this.restoreTextInput(row, preserveValue)
      return
    }

    const previousOp = opSelect.value
    const ops = [...spec.ops]
    if (preserveValue && previousOp && !ops.some(([, code]) => code === previousOp)) {
      ops.push([OP_LABELS[previousOp] || previousOp, previousOp])
    }

    opSelect.innerHTML = ""
    ops.forEach(([label, code]) => {
      const opt = document.createElement("option")
      opt.value = code
      opt.textContent = label
      opSelect.appendChild(opt)
    })
    opSelect.value = ops.some(([, code]) => code === previousOp) ? previousOp : ops[0][1]

    this.syncValueControl(row, { preserveValue })
  }

  syncValueControl(row, { preserveValue }) {
    const fieldSelect = row.querySelector("[data-filter-field]")
    const opSelect = row.querySelector("[data-filter-op]")
    const valueField = row.querySelector("[data-filter-value-field]")
    const rawInput = row.querySelector("[data-filter-value-input]")
    const slot = row.querySelector("[data-filter-value-slot]")
    if (!fieldSelect || !opSelect || !valueField || !rawInput || !slot) return

    const spec = this.schemaValue[fieldSelect.value]
    const op = opSelect.value

    if (VALUELESS_OPS.has(op)) {
      valueField.hidden = true
      slot.innerHTML = ""
      rawInput.value = ""
      return
    }

    valueField.hidden = false
    if (!spec || op === "contains") {
      this.restoreTextInput(row, preserveValue)
      return
    }

    const currentValue = preserveValue ? rawInput.value : ""
    const kind = spec.kind
    const options = spec.options || []

    if (kind === "date" || kind === "datetime") {
      this.renderDateControl(rawInput, slot, options, currentValue)
    } else if (kind === "number") {
      this.renderNumberControl(rawInput, slot, currentValue)
    } else if (kind === "checkbox" || kind === "stage" || kind === "member" || kind === "pipeline" || kind === "status" || kind === "select" || (kind === "tag" && options.length > 0)) {
      this.renderSelectControl(rawInput, slot, options, currentValue)
    } else {
      this.restoreTextInput(row, preserveValue)
    }
  }

  renderDateControl(rawInput, slot, relativeOptions, currentValue) {
    const controlId = this.claimInputId(rawInput)
    rawInput.type = "hidden"
    rawInput.hidden = true
    slot.innerHTML = ""
    slot.classList.add("filter-value-slot--date")

    const preset = document.createElement("select")
    preset.className = "input"
    preset.setAttribute("aria-label", "Relative date")

    const specificOpt = document.createElement("option")
    specificOpt.value = "__date__"
    specificOpt.textContent = "Specific date"
    preset.appendChild(specificOpt)

    relativeOptions.forEach(([label, val]) => {
      const opt = document.createElement("option")
      opt.value = val
      opt.textContent = label
      preset.appendChild(opt)
    })

    const isToken = currentValue.startsWith("@today")
    if (isToken && !relativeOptions.some(([, val]) => val === currentValue)) {
      const extra = document.createElement("option")
      extra.value = currentValue
      extra.textContent = currentValue
      preset.appendChild(extra)
    }

    const dateInput = document.createElement("input")
    dateInput.type = "date"
    dateInput.className = "input"
    if (controlId) {
      dateInput.id = controlId
    } else {
      dateInput.setAttribute("aria-label", "Value")
    }

    if (isToken) {
      preset.value = currentValue
      dateInput.hidden = true
      rawInput.value = currentValue
    } else {
      preset.value = "__date__"
      const datePart = currentValue.slice(0, 10)
      dateInput.value = ISO_DATE_RE.test(datePart) ? datePart : ""
      rawInput.value = currentValue
    }

    preset.addEventListener("change", () => {
      this.clearError(rawInput.closest("[data-filter-row]"))
      if (preset.value === "__date__") {
        dateInput.hidden = false
        rawInput.value = dateInput.value
        dateInput.focus()
      } else {
        dateInput.hidden = true
        rawInput.value = preset.value
      }
    })

    dateInput.addEventListener("input", () => {
      this.clearError(rawInput.closest("[data-filter-row]"))
      rawInput.value = dateInput.value
    })
    dateInput.addEventListener("change", () => {
      this.clearError(rawInput.closest("[data-filter-row]"))
      rawInput.value = dateInput.value
    })

    slot.appendChild(dateInput)
    slot.appendChild(preset)
  }

  renderNumberControl(rawInput, slot, currentValue) {
    const controlId = this.claimInputId(rawInput)
    rawInput.type = "hidden"
    rawInput.hidden = true
    slot.innerHTML = ""
    slot.classList.remove("filter-value-slot--date")

    const numInput = document.createElement("input")
    numInput.type = "number"
    numInput.step = "any"
    numInput.className = "input"
    numInput.placeholder = "Enter a number"
    numInput.value = currentValue
    if (controlId) {
      numInput.id = controlId
    } else {
      numInput.setAttribute("aria-label", "Value")
    }
    rawInput.value = currentValue

    const sync = () => {
      this.clearError(rawInput.closest("[data-filter-row]"))
      rawInput.value = numInput.value
    }
    numInput.addEventListener("input", sync)
    numInput.addEventListener("change", sync)

    slot.appendChild(numInput)
  }

  renderSelectControl(rawInput, slot, options, currentValue) {
    const controlId = this.claimInputId(rawInput)
    rawInput.type = "hidden"
    rawInput.hidden = true
    slot.innerHTML = ""
    slot.classList.remove("filter-value-slot--date")

    const select = document.createElement("select")
    select.className = "input"
    if (controlId) {
      select.id = controlId
    } else {
      select.setAttribute("aria-label", "Value")
    }

    options.forEach(([label, val]) => {
      const opt = document.createElement("option")
      opt.value = val
      opt.textContent = label
      select.appendChild(opt)
    })

    const match = options.find(([, val]) => val.toLowerCase() === currentValue.toLowerCase())
    if (match) {
      select.value = match[1]
      rawInput.value = match[1]
    } else if (currentValue) {
      const extra = document.createElement("option")
      extra.value = currentValue
      extra.textContent = currentValue
      select.appendChild(extra)
      select.value = currentValue
      rawInput.value = currentValue
    } else if (options.length > 0) {
      select.value = options[0][1]
      rawInput.value = options[0][1]
    }

    select.addEventListener("change", () => {
      this.clearError(rawInput.closest("[data-filter-row]"))
      rawInput.value = select.value
    })

    slot.appendChild(select)
  }

  restoreTextInput(row, preserveValue) {
    const rawInput = row.querySelector("[data-filter-value-input]")
    const slot = row.querySelector("[data-filter-value-slot]")
    const valueField = row.querySelector("[data-filter-value-field]")
    if (!rawInput || !slot) return

    if (valueField) valueField.hidden = false
    slot.innerHTML = ""
    slot.classList.remove("filter-value-slot--date")
    rawInput.type = "text"
    rawInput.hidden = false
    if (rawInput.dataset.originalId && !rawInput.id) {
      rawInput.id = rawInput.dataset.originalId
    }
    if (!preserveValue) rawInput.value = ""
  }

  claimInputId(rawInput) {
    if (rawInput.id) {
      rawInput.dataset.originalId = rawInput.id
      rawInput.removeAttribute("id")
    }
    return rawInput.dataset.originalId || ""
  }

  clearError(row) {
    if (!row) return
    const valueField = row.querySelector("[data-filter-value-field]")
    if (valueField) valueField.classList.remove("field--error")
    const err = row.querySelector("[data-filter-error]")
    if (err) err.remove()
  }
}
