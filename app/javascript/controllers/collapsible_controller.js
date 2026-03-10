import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="collapsible"
export default class extends Controller {
  static targets = ["content", "icon"]

  toggle() {
    this.contentTargets.forEach(el => el.classList.toggle("d-none"))
    if (this.hasIconTarget) {
      this.iconTarget.classList.toggle("fa-chevron-down")
      this.iconTarget.classList.toggle("fa-chevron-up")
    }
  }
}
