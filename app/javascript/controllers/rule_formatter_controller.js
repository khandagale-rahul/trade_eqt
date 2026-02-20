import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.format()
    this.element.addEventListener("blur", () => this.format())
  }

  format() {
    const value = this.element.value
    if (!value.trim()) return

    this.element.value = value.trim().replace(/ (&&|\|\|) /g, " $1\n")
  }
}
