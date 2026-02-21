import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="stop-loss-toggle"
export default class extends Controller {
  static targets = ["checkbox", "fields"]

  connect() {
    this.update()
  }

  toggle() {
    this.update()
  }

  update() {
    if (this.checkboxTarget.checked) {
      this.fieldsTarget.style.display = ""
    } else {
      this.fieldsTarget.style.display = "none"
    }
  }
}
