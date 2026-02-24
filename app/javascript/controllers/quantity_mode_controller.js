import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="quantity-mode"
export default class extends Controller {
  static targets = ["quantityField", "marginField", "modeInput"]

  connect() {
    this.toggleVisibility()
  }

  update() {
    this.toggleVisibility()
    this.clearHiddenFields()
  }

  toggleVisibility() {
    const mode = this.modeInputTargets.find(input => input.checked)?.value

    if (mode === "margin_based") {
      this.quantityFieldTarget.style.display = "none"
      this.marginFieldTarget.style.display = ""
    } else if (mode === "fixed") {
      this.quantityFieldTarget.style.display = ""
      this.marginFieldTarget.style.display = "none"
    } else if (mode === "margin_capped") {
      this.quantityFieldTarget.style.display = ""
      this.marginFieldTarget.style.display = ""
    }
  }

  clearHiddenFields() {
    const mode = this.modeInputTargets.find(input => input.checked)?.value

    if (mode === "margin_based") {
      this.quantityFieldTarget.querySelector("input").value = ""
    } else if (mode === "fixed") {
      this.marginFieldTarget.querySelector("input").value = ""
    }
    // margin_capped: both fields visible, nothing to clear
  }
}
