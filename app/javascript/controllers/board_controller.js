import { Controller } from "@hotwired/stimulus"

// The deal board: native drag and drop between stage columns, and a stage
// picker for narrow screens. A drop submits the card's own move form (the same
// one its menu offers for keyboard and touch), so Turbo Streams redraw both columns.
export default class extends Controller {
  static targets = ["column", "picker"]

  connect() {
    this.draggedId = null
  }

  columnTargetConnected() {
    this.showActive()
  }

  pick() {
    this.showActive()
  }

  showActive() {
    if (!this.hasPickerTarget) return
    const id = this.pickerTarget.value
    this.columnTargets.forEach((column) => {
      column.classList.toggle("is-active-stage", column.dataset.stageId === id)
    })
  }

  dragstart(event) {
    const card = event.currentTarget
    this.draggedId = card.dataset.dealId
    card.classList.add("is-dragging")
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", this.draggedId)
  }

  dragend(event) {
    event.currentTarget.classList.remove("is-dragging")
    this.clearTargets()
    this.draggedId = null
  }

  dragover(event) {
    if (!this.draggedId) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    event.currentTarget.classList.add("is-drop-target")
  }

  dragleave(event) {
    if (!event.currentTarget.contains(event.relatedTarget)) {
      event.currentTarget.classList.remove("is-drop-target")
    }
  }

  drop(event) {
    event.preventDefault()
    const id = this.draggedId || event.dataTransfer.getData("text/plain")
    const column = event.currentTarget
    this.clearTargets()
    if (!id) return

    const card = this.element.querySelector(`[data-deal-id="${CSS.escape(id)}"]`)
    const form = card && card.querySelector("form[data-board-move]")
    if (!form || card.closest("[data-board-target='column']") === column) return

    form.querySelector("select[name='stage_id']").value = column.dataset.stageId
    form.requestSubmit()
  }

  clearTargets() {
    this.columnTargets.forEach((column) => column.classList.remove("is-drop-target"))
  }
}
