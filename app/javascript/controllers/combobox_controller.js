import { Controller } from "@hotwired/stimulus"
import { isForThisPage } from "signed_in"

// Searchable ARIA combobox for picking a contact or company without loading
// every record into a <select>. Queries the JSON picker endpoint on focus/input
// and keeps the submitted record ID in a hidden input.
export default class extends Controller {
  static targets = ["input", "hidden", "listbox", "clear"]
  static values = {
    url: String,
    allowBlank: { type: Boolean, default: false },
    blankLabel: { type: String, default: "None" },
    delay: { type: Number, default: 150 },
    requiredMessage: { type: String, default: "Choose an option from the list." }
  }

  connect() {
    this.selectedId = this.hiddenTarget.value
    this.selectedLabel = this.inputTarget.value
    this.options = []
    this.activeIndex = -1
    this.timer = null
    this.abortController = null
    this.updateClearButton()
  }

  disconnect() {
    window.clearTimeout(this.timer)
    this.abortController?.abort()
  }

  open() {
    this.fetchOptions(this.expectedQuery())
  }

  onInput() {
    this.abortController?.abort()
    window.clearTimeout(this.timer)

    const query = this.inputTarget.value
    this.hiddenTarget.value = ""
    this.options = []
    this.activeIndex = -1
    this.listboxTarget.replaceChildren()
    this.listboxTarget.hidden = true

    if (query.trim() === "") {
      this.selectedId = ""
      this.selectedLabel = ""
      this.inputTarget.setCustomValidity("")
    } else {
      this.inputTarget.setCustomValidity(this.requiredMessageValue)
    }

    this.updateClearButton()
    this.timer = window.setTimeout(() => this.fetchOptions(query.trim()), this.delayValue)
  }

  onKeydown(event) {
    if (event.key === "ArrowDown") {
      event.preventDefault()
      if (this.listboxTarget.hidden) {
        this.open()
      } else if (this.options.length > 0) {
        this.setActiveIndex(Math.min(this.activeIndex + 1, this.options.length - 1))
      }
    } else if (event.key === "ArrowUp") {
      if (this.listboxTarget.hidden || this.options.length === 0) return
      event.preventDefault()
      this.setActiveIndex(Math.max(this.activeIndex - 1, 0))
    } else if (event.key === "Enter") {
      if (!this.listboxTarget.hidden && this.activeIndex >= 0 && this.options[this.activeIndex]) {
        event.preventDefault()
        this.chooseOption(this.options[this.activeIndex])
      }
    } else if (event.key === "Escape") {
      if (this.listboxTarget.hidden) return
      event.preventDefault()
      this.restoreSelection()
      this.close()
    }
  }

  onFocusout(event) {
    if (this.element.contains(event.relatedTarget)) return
    this.close()
  }

  clear(event) {
    event.preventDefault()
    this.selectedId = ""
    this.selectedLabel = ""
    this.hiddenTarget.value = ""
    this.inputTarget.value = ""
    this.inputTarget.setCustomValidity("")
    this.updateClearButton()
    this.close()
    this.hiddenTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  async fetchOptions(query) {
    this.abortController?.abort()
    const controller = new AbortController()
    this.abortController = controller

    const url = new URL(this.urlValue, window.location.origin)
    if (query) url.searchParams.set("q", query)

    try {
      const response = await fetch(url.toString(), {
        headers: { Accept: "application/json" },
        signal: controller.signal
      })
      if (!response.ok || !isForThisPage(response)) return

      const data = await response.json()
      if (controller.signal.aborted || this.abortController !== controller) return
      if (query !== this.expectedQuery()) return

      const items = Array.isArray(data.results) ? data.results : []
      this.options = []

      if (this.allowBlankValue && query === "") {
        this.options.push({ id: "", label: this.blankLabelValue, subtitle: null, blank: true })
      }
      for (const item of items) {
        this.options.push(item)
      }

      this.renderOptions()
    } catch (error) {
      if (error.name !== "AbortError") throw error
    }
  }

  expectedQuery() {
    const currentText = this.inputTarget.value.trim()
    // When reopening on an already-selected value, show the default list so
    // the user can browse without having to clear the field first.
    return (this.selectedId && currentText === this.selectedLabel) ? "" : currentText
  }

  renderOptions() {
    const list = this.listboxTarget
    list.replaceChildren()
    this.activeIndex = -1

    if (this.options.length === 0) {
      const empty = document.createElement("li")
      empty.className = "combobox__empty"
      empty.setAttribute("role", "presentation")
      empty.textContent = "No matches found"
      list.appendChild(empty)
    } else {
      this.options.forEach((option, index) => {
        const li = document.createElement("li")
        li.id = `${this.listboxTarget.id}_option_${index}`
        li.className = option.blank ? "combobox__option combobox__option--blank" : "combobox__option"
        li.setAttribute("role", "option")
        li.setAttribute("aria-selected", String(option.id) === this.selectedId ? "true" : "false")

        const labelEl = document.createElement("span")
        labelEl.className = "combobox__label"
        labelEl.textContent = option.label
        li.appendChild(labelEl)

        if (option.subtitle) {
          const subEl = document.createElement("span")
          subEl.className = "combobox__subtitle"
          subEl.textContent = option.subtitle
          li.appendChild(subEl)
        }

        // Prevent input blur before selection completes.
        li.addEventListener("mousedown", (event) => {
          event.preventDefault()
          this.chooseOption(option)
        })
        li.addEventListener("mouseenter", () => this.setActiveIndex(index))

        list.appendChild(li)
      })
    }

    list.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")

    if (this.options.length > 0) {
      const selectedIdx = this.options.findIndex((o) => String(o.id) === this.selectedId)
      this.setActiveIndex(selectedIdx >= 0 ? selectedIdx : 0)
    }
  }

  setActiveIndex(index) {
    const items = this.listboxTarget.querySelectorAll('[role="option"]')
    items.forEach((el, i) => {
      el.classList.toggle("combobox__option--active", i === index)
    })
    this.activeIndex = index
    const active = items[index]
    if (active) {
      this.inputTarget.setAttribute("aria-activedescendant", active.id)
      active.scrollIntoView({ block: "nearest" })
    } else {
      this.inputTarget.removeAttribute("aria-activedescendant")
    }
  }

  chooseOption(option) {
    this.selectedId = option.id ? String(option.id) : ""
    this.selectedLabel = option.blank ? "" : option.label
    this.hiddenTarget.value = this.selectedId
    this.inputTarget.value = this.selectedLabel
    this.inputTarget.setCustomValidity("")
    this.updateClearButton()
    this.close()
    this.hiddenTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  restoreSelection() {
    this.hiddenTarget.value = this.selectedId
    this.inputTarget.value = this.selectedLabel
    this.inputTarget.setCustomValidity("")
    this.updateClearButton()
  }

  close() {
    window.clearTimeout(this.timer)
    this.abortController?.abort()
    this.listboxTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
    this.activeIndex = -1
  }

  updateClearButton() {
    if (!this.hasClearTarget) return
    const hasValue = this.hiddenTarget.value !== "" || this.inputTarget.value !== ""
    this.clearTarget.hidden = !hasValue
  }
}
