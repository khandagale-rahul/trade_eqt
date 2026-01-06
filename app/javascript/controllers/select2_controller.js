import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="select2"
export default class extends Controller {
  connect() {
    $(this.element).select2({
      theme: 'bootstrap-5',
      width: '100%',
      allowClear: true,
      closeOnSelect: false,
      selectionCssClass: 'select2-selection--multiple-custom'
    });
  }

  disconnect() {
    if ($(this.element).data('select2')) {
      $(this.element).select2('destroy');
    }
  }
}
