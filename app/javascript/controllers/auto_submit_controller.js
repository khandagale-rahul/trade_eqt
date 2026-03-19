import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="auto-submit"
// Submits the form when any input/select fires a "change" event.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
