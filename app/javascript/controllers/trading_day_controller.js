import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    date: String
  }

  async toggle(event) {
    event.preventDefault()

    const dateObj = new Date(this.dateValue + 'T00:00:00')
    const formattedDate = dateObj.toLocaleDateString('en-IN', {
      weekday: 'long',
      year: 'numeric',
      month: 'long',
      day: 'numeric'
    })

    // Show confirmation alert
    if (!confirm(`Toggle trading status for ${formattedDate}?`)) {
      return
    }

    try {
      const response = await fetch('/admin/trading_days/toggle', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.csrfToken
        },
        body: JSON.stringify({ date: this.dateValue })
      })

      if (response.ok) {
        const data = await response.json()
        const status = data.active ? 'ACTIVE' : 'INACTIVE'
        alert(`Trading day status updated to: ${status}`)
        // Reload page to show updated state
        window.location.reload()
      } else {
        alert('Failed to toggle trading day status')
      }
    } catch (error) {
      console.error('Error:', error)
      alert('An error occurred while updating trading day status')
    }
  }

  get csrfToken() {
    return document.querySelector('meta[name="csrf-token"]').content
  }
}
