import { Controller } from "@hotwired/stimulus"

// The deal board: native drag and drop between stage columns and onto the Won
// and Lost zones that show while a card is dragged, and a stage picker for
// narrow screens. A drop submits one of the card's own forms (the ones its
// menu offers for keyboard and touch), so Turbo Streams redraw the columns; a
// drop on Lost first asks for the reason. Empty stages collapse to a slim rail
// that still takes a drop. The redrawn card (or, once a deal leaves the board,
// its old column) takes focus.
export default class extends Controller {
  static targets = ["column", "picker", "outcomes", "outcome", "focus", "lostDialog", "lostForm", "lostName", "lostReason"]

  connect() {
    this.draggedId = null
    // Delegated, so a column Turbo Streams just redrew toggles at once.
    this.onToggle = (event) => {
      const button = event.target.closest(".board-column__toggle")
      if (button && this.element.contains(button)) this.toggle(button)
    }
    this.element.addEventListener("click", this.onToggle)
  }

  disconnect() {
    this.element.removeEventListener("click", this.onToggle)
  }

  columnTargetConnected(column) {
    this.countIn(column)
    this.showActive()
  }

  // A card or heading the server marked: the deal just moved, or the column it left.
  focusTargetConnected(element) {
    delete element.dataset.boardTarget
    requestAnimationFrame(() => element.focus())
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

  // Keeps the phone stage picker's counts in step with a redrawn column.
  countIn(column) {
    if (!this.hasPickerTarget) return
    const option = Array.from(this.pickerTarget.options).find((o) => o.value === column.dataset.stageId)
    if (option) option.textContent = `${column.dataset.stageName} (${column.dataset.count})`
  }

  // An empty stage starts as a slim rail; its toggle opens or closes it.
  toggle(button) {
    const column = button.closest("[data-board-target='column']")
    const collapsed = column.classList.toggle("is-collapsed")
    button.setAttribute("aria-expanded", String(!collapsed))
  }

  dragstart(event) {
    const card = event.currentTarget
    this.draggedId = card.dataset.dealId
    card.classList.add("is-dragging")
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", this.draggedId)
    // Shown after the drag has begun: changing the page in dragstart can cancel it.
    setTimeout(() => { if (this.draggedId && this.hasOutcomesTarget) this.outcomesTarget.hidden = false })
  }

  dragend(event) {
    event.currentTarget.classList.remove("is-dragging")
    this.clearTargets()
    this.draggedId = null
    if (this.hasOutcomesTarget) this.outcomesTarget.hidden = true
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
    const card = this.droppedCard(event)
    const column = event.currentTarget
    if (!card || card.closest("[data-board-target='column']") === column) return

    const form = card.querySelector("form[data-board-move]")
    form.querySelector("select[name='stage_id']").value = column.dataset.stageId
    form.requestSubmit()
  }

  // Won submits the card's own win form; Lost asks for the reason first.
  dropOutcome(event) {
    event.preventDefault()
    const card = this.droppedCard(event)
    if (!card) return

    if (event.currentTarget.dataset.outcome === "won") {
      card.querySelector("form[data-board-outcome='won']").requestSubmit()
    } else {
      this.askLost(card)
    }
  }

  askLost(card) {
    this.lostCard = card
    this.lostFormTarget.action = card.querySelector("form[data-board-outcome='lost']").action
    this.lostNameTarget.textContent = card.dataset.dealName
    this.lostReasonTarget.value = ""
    this.lostDialogTarget.showModal()
    this.lostReasonTarget.focus()
  }

  cancelLost() {
    this.lostDialogTarget.close()
    this.lostCard?.querySelector(".deal__name")?.focus()
    this.lostCard = null
  }

  // turbo:submit-end on the reason form
  closeLost() {
    this.lostDialogTarget.close()
    this.lostCard = null
  }

  droppedCard(event) {
    const id = this.draggedId || event.dataTransfer.getData("text/plain")
    this.clearTargets()
    if (!id) return null
    return this.element.querySelector(`.deal[data-deal-id="${CSS.escape(id)}"]`)
  }

  clearTargets() {
    this.columnTargets.concat(this.outcomeTargets).forEach((zone) => zone.classList.remove("is-drop-target"))
  }
}
