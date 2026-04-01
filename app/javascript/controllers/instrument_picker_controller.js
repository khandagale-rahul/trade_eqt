import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    instruments: Array,
    selectedIds: Array,
    fieldName: { type: String, default: "strategy[pre_rule_execution_attributes][instrument_ids][]" }
  }

  static targets = [
    "availableList", "selectedList",
    "availableSearch", "selectedSearch",
    "hiddenContainer", "availableCount", "selectedCount"
  ]

  connect() {
    this.selectedSet = new Set(this.selectedIdsValue.map(Number))
    this.checkedIndexIds = new Set()
    this.render()
  }

  toggleIndex(event) {
    const id = Number(event.target.dataset.indexId)
    if (event.target.checked) {
      this.checkedIndexIds.add(id)
    } else {
      this.checkedIndexIds.delete(id)
    }
    this.renderAvailable()
  }

  select(event) {
    const id = Number(event.currentTarget.dataset.instrumentId)
    this.selectedSet.add(id)
    this.renderAvailable()
    this.renderSelected()
    this.syncHiddenInputs()
  }

  deselect(event) {
    const id = Number(event.currentTarget.dataset.instrumentId)
    this.selectedSet.delete(id)
    this.renderAvailable()
    this.renderSelected()
    this.syncHiddenInputs()
  }

  filterAvailable() {
    this.renderAvailable()
  }

  filterSelected() {
    this.renderSelected()
  }

  selectAll() {
    this.filteredAvailable().forEach(inst => this.selectedSet.add(inst.id))
    this.render()
  }

  deselectAll() {
    this.filteredSelected().forEach(inst => this.selectedSet.delete(inst.id))
    this.render()
  }

  // Private

  filteredAvailable() {
    const query = this.availableSearchTarget.value.toLowerCase()
    return this.instrumentsValue.filter(inst => {
      if (this.selectedSet.has(inst.id)) return false
      if (this.checkedIndexIds.size > 0) {
        if (!inst.index_ids.some(id => this.checkedIndexIds.has(id))) return false
      }
      if (query && !inst.name.toLowerCase().includes(query)) return false
      return true
    })
  }

  filteredSelected() {
    const query = this.selectedSearchTarget.value.toLowerCase()
    return this.instrumentsValue.filter(inst => {
      if (!this.selectedSet.has(inst.id)) return false
      if (query && !inst.name.toLowerCase().includes(query)) return false
      return true
    })
  }

  renderAvailable() {
    const items = this.filteredAvailable()
    this.availableCountTarget.textContent = items.length
    this.availableListTarget.innerHTML = items.map(inst =>
      `<div class="picker-item" data-action="click->instrument-picker#select" data-instrument-id="${inst.id}">${this.escapeHtml(inst.name)}</div>`
    ).join("")
  }

  renderSelected() {
    const items = this.filteredSelected()
    this.selectedCountTarget.textContent = items.length
    this.selectedListTarget.innerHTML = items.map(inst =>
      `<div class="picker-item d-flex justify-content-between align-items-center"><span>${this.escapeHtml(inst.name)}</span><button type="button" class="btn btn-link btn-sm p-0 text-danger" data-action="click->instrument-picker#deselect" data-instrument-id="${inst.id}">✕</button></div>`
    ).join("")
  }

  escapeHtml(str) {
    return str.replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]))
  }

  render() {
    this.renderAvailable()
    this.renderSelected()
    this.syncHiddenInputs()
  }

  syncHiddenInputs() {
    this.hiddenContainerTarget.innerHTML = Array.from(this.selectedSet).map(id =>
      `<input type="hidden" name="${this.fieldNameValue}" value="${id}">`
    ).join("")
  }
}
