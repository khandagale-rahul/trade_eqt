import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["table"]

  connect() {
    this.currentColumn = null
    this.ascending = true
    this.addSortHeaders()
  }

  addSortHeaders() {
    const headers = this.tableTarget.querySelectorAll("thead th")
    headers.forEach((th, index) => {
      if (th.dataset.sortDisable) return
      th.style.cursor = "pointer"
      th.style.userSelect = "none"
      th.addEventListener("click", () => this.sort(index, th))
    })
  }

  sort(columnIndex, th) {
    if (this.currentColumn === columnIndex) {
      this.ascending = !this.ascending
    } else {
      this.currentColumn = columnIndex
      this.ascending = true
    }

    this.clearIndicators()
    th.dataset.sortDir = this.ascending ? "asc" : "desc"

    const tbody = this.tableTarget.querySelector("tbody")
    const rows = Array.from(tbody.querySelectorAll("tr"))

    rows.sort((a, b) => {
      const cellA = a.cells[columnIndex]
      const cellB = b.cells[columnIndex]
      if (!cellA || !cellB) return 0

      const valA = this.parseValue(cellA.textContent.trim())
      const valB = this.parseValue(cellB.textContent.trim())

      let result
      if (typeof valA === "number" && typeof valB === "number") {
        result = valA - valB
      } else {
        result = String(valA).localeCompare(String(valB), undefined, { numeric: true, sensitivity: "base" })
      }

      return this.ascending ? result : -result
    })

    rows.forEach(row => tbody.appendChild(row))
  }

  parseValue(text) {
    // Handle change column: "+1.50 (0.75%)" -> extract first number
    const changeMatch = text.match(/^([+-]?\d+\.?\d*)/)
    if (changeMatch) {
      const num = parseFloat(changeMatch[1])
      if (!isNaN(num)) return num
    }
    return text
  }

  clearIndicators() {
    this.tableTarget.querySelectorAll("thead th").forEach(th => {
      delete th.dataset.sortDir
    })
  }
}
