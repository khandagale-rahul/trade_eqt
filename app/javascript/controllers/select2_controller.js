import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="select2"
export default class extends Controller {
  static values = { allowClear: { type: Boolean, default: true } }

  connect() {
    const $el = $(this.element);
    const isMultiple = this.element.multiple;

    $el.select2({
      theme: 'bootstrap-5',
      width: '100%',
      allowClear: this.allowClearValue,
      closeOnSelect: !isMultiple,
      selectionCssClass: 'select2-selection--multiple-custom'
    });

    // Bridge select2 events to a native DOM event so Stimulus can listen
    $el.on('select2:select select2:unselect', () => {
      this.element.dispatchEvent(new Event('change', { bubbles: true }))
    });

    if (isMultiple) {
      this._addSelectAll($el);
    }
  }

  _addSelectAll($el) {
    $el.on('select2:open', () => {
      const $dropdown = $('.select2-results');

      // Avoid duplicate
      if ($dropdown.find('.select2-select-all').length) return;

      const $selectAll = $('<li class="select2-results__option select2-select-all" style="cursor:pointer; padding:6px 12px; font-weight:bold; border-bottom:1px solid #ddd;">Select All</li>');

      $selectAll.on('mousedown', (e) => {
        e.preventDefault();
        e.stopPropagation();
        const allValues = $el.find('option').map((_, opt) => opt.value).get().filter(v => v !== '');
        const currentValues = $el.val() || [];

        if (currentValues.length === allValues.length) {
          $el.val([]).trigger('change.select2');
        } else {
          $el.val(allValues).trigger('change.select2');
        }
      });

      $dropdown.prepend($selectAll);
    });
  }

  disconnect() {
    if ($(this.element).data('select2')) {
      $(this.element).select2('destroy');
    }
  }
}
