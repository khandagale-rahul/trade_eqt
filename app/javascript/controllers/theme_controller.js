import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["icon"]

  connect() {
    this.updateIcon(document.documentElement.dataset.bsTheme)
  }

  toggle() {
    const html = document.documentElement
    const current = html.dataset.bsTheme
    const next = current === "dark" ? "light" : "dark"
    html.dataset.bsTheme = next
    document.cookie = `theme=${next}; path=/; max-age=${60 * 60 * 24 * 365}`
    this.updateIcon(next)
  }

  updateIcon(theme) {
    this.iconTargets.forEach(icon => {
      icon.className = theme === "dark" ? "bi bi-moon-fill" : "bi bi-sun-fill"
    })
  }
}
