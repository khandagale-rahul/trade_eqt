import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="nav"
export default class extends Controller {
  static targets = ["menu"]

  connect() {
    this.outsideClick = this.closeOnOutsideClick.bind(this)
    document.addEventListener("click", this.outsideClick)
  }

  disconnect() {
    document.removeEventListener("click", this.outsideClick)
  }

  toggle(event) {
    event.stopPropagation()
    this.menuTarget.classList.toggle("open")
    this.element.querySelector(".public-nav-hamburger").classList.toggle("open")
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) {
      this.menuTarget.classList.remove("open")
      const btn = this.element.querySelector(".public-nav-hamburger")
      if (btn) btn.classList.remove("open")
    }
  }
}
