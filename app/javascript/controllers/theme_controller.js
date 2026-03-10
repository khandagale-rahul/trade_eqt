import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  toggle() {
    const html = document.documentElement
    const next = html.dataset.bsTheme === "dark" ? "light" : "dark"
    document.body.classList.add("hold-transition")
    html.dataset.bsTheme = next
    document.cookie = `theme=${next}; path=/; max-age=${60 * 60 * 24 * 365}`
    requestAnimationFrame(() => requestAnimationFrame(() => {
      document.body.classList.remove("hold-transition")
    }))
  }
}
