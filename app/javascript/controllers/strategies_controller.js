import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="strategies"
export default class extends Controller {
  static values = {
    preScanType: String
  }

  connect() {
    this.togglePreRuleFilters(this.preScanTypeValue)
  }

  instrumentFilterSelect(event) {
    const selectedValue = event.target.value;
    this.togglePreRuleFilters(selectedValue)
  }

  togglePreRuleFilters(selectedValue) {
    if (selectedValue == 'screener_based') {
      $('#screener_field').show()
      $('#custom').hide()
    } else if (selectedValue == 'custom') {
      $('#custom').show()
      $('#screener_field').hide()
    }
  }
}
