import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="modal"
export default class extends Controller {
  static targets = ["dialog", "frame"]
  static values = { frameUrl: String }

  open() {
    if (this.hasFrameTarget && this.frameUrlValue && !this.frameTarget.src) {
      this.frameTarget.src = this.frameUrlValue
    }
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  clickOutside(event) {
    if (event.target === this.dialogTarget) {
      this.close()
    }
  }
}
