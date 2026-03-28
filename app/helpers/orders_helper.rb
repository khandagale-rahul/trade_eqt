module OrdersHelper
  EVENT_TYPE_LABELS = {
    "order_created"          => "Order Created",
    "order_placed"           => "Placed at Broker",
    "order_reconciled"       => "Reconciled",
    "placement_failed"       => "Placement Failed",
    "order_cancelled"        => "Cancellation Sent",
    "order_modified"         => "Order Modified",
    "sl_created"             => "SL Created",
    "sl_placed"              => "SL Placed",
    "sl_converted_to_market" => "SL → Market",
    "broker_postback"        => "Broker Update",
    "trades_synced"          => "Trades Synced",
    "charges_synced"         => "Charges Synced",
    "error"                  => "Error"
  }.freeze

  EVENT_DOT_CLASSES = {
    "order_created"          => "dot-info",
    "order_placed"           => "dot-primary",
    "order_reconciled"       => "dot-warning",
    "placement_failed"       => "dot-danger",
    "order_cancelled"        => "dot-dark",
    "order_modified"         => "dot-warning",
    "sl_created"             => "dot-secondary",
    "sl_placed"              => "dot-secondary",
    "sl_converted_to_market" => "dot-warning",
    "broker_postback"        => "dot-primary",
    "trades_synced"          => "dot-success",
    "charges_synced"         => "dot-success",
    "error"                  => "dot-danger"
  }.freeze

  ORDER_ROLE_BADGE_CLASSES = {
    "entry" => "bg-primary",
    "sl"    => "bg-warning text-dark",
    "exit"  => "bg-danger"
  }.freeze

  def event_type_label(event_type)
    EVENT_TYPE_LABELS[event_type] || event_type.humanize
  end

  def event_dot_class(event_type)
    EVENT_DOT_CLASSES[event_type] || "dot-secondary"
  end

  def order_role_badge(event)
    role = event.order_log&.order_role
    return "".html_safe if role.blank?

    css = ORDER_ROLE_BADGE_CLASSES[role] || "bg-secondary"
    tag.span(role.upcase, class: "badge #{css} ms-1", style: "font-size:0.65em")
  end

  def order_log_button(entry_order)
    log_url = log_order_path(entry_order)
    tag.div(data: { controller: "drawer", drawer_url_value: log_url }) do
      button = tag.button(class: "btn btn-link p-0 text-muted", type: "button",
                          title: "View Order Log", data: { action: "drawer#open" }) do
        tag.i(class: "bi bi-journal-text")
      end

      drawer = tag.dialog(class: "order-log-drawer",
                          data: { drawer_target: "dialog", action: "click->drawer#clickOutside" }) do
        tag.turbo_frame(id: "order-log-frame", data: { drawer_target: "frame" })
      end

      button + drawer
    end
  end

  STATUS_BADGE_CLASSES = {
    "pending" => "bg-secondary",
    "placed" => "bg-primary",
    "open" => "bg-info",
    "trigger_pending" => "bg-warning text-dark",
    "completed" => "bg-success",
    "rejected" => "bg-danger",
    "cancelled" => "bg-dark"
  }.freeze

  def order_status_badge_class(status)
    STATUS_BADGE_CLASSES[status] || "bg-secondary"
  end

  def transaction_type_badge(order)
    if order.transaction_type_buy?
      tag.span("B", class: "badge bg-success")
    else
      tag.span("S", class: "badge bg-danger")
    end
  end

  def quantity_display(order)
    "#{order.filled_quantity || 0}/#{order.quantity}"
  end

  def pnl_display(entry_order)
    charges_present = entry_order.charge.present?
    pnl = charges_present ? entry_order.net_pnl : entry_order.realized_pnl
    return "-" if pnl.nil?

    css_class = pnl >= 0 ? "text-success" : "text-danger"
    prefix = pnl >= 0 ? "+" : ""
    label = charges_present ? tag.span("net", class: "text-muted ms-1 fw-normal", style: "font-size:0.7em") : "".html_safe

    tag.span(class: "d-inline-flex align-items-center gap-1") do
      tag.span("#{prefix}#{number_with_precision(pnl, precision: 2)}", class: css_class) + label
    end
  end

  def charges_modal(entry_order, exit_order)
    return "".html_safe unless entry_order.charge || exit_order&.charge

    tag.div(data: { controller: "modal" }) do
      button = tag.button(class: "btn btn-link p-0 text-muted", type: "button",
                          title: "View Charges", data: { action: "modal#open" }) do
        tag.i(class: "bi bi-receipt")
      end

      dialog = tag.dialog(class: "charges-dialog", data: { modal_target: "dialog",
                                                            action: "click->modal#clickOutside" }) do
        tag.div(class: "charges-dialog-content") do
          header + charges_table(entry_order, exit_order)
        end
      end

      button + dialog
    end
  end

  def order_time_display(order)
    time = order.placed_at || order.created_at
    time.strftime("%H:%M:%S")
  end

  def price_display(price)
    price&.positive? ? number_with_precision(price, precision: 2) : "-"
  end

  private

  def header
    tag.div(class: "charges-dialog-header") do
      tag.h6("Order Charges", class: "mb-0") +
        tag.button("", class: "btn-close btn-close-white btn-sm",
                   data: { action: "modal#close" }, "aria-label": "Close", type: "button")
    end
  end

  def charges_table(entry_order, exit_order)
    entry_charge = entry_order.charge
    exit_charge = exit_order&.charge

    rows = [
      [ "Brokerage",         :brokerage ],
      [ "STT / CTT",         :transaction_tax ],
      [ "Exchange Turnover", :exchange_turnover_charge ],
      [ "SEBI Turnover",     :sebi_turnover_charge ],
      [ "Clearing",          :clearing_charge ],
      [ "Stamp Duty",        :stamp_duty ],
      [ "GST",               :gst_total ]
    ]

    tag.div(class: "charges-dialog-body") do
      tag.table(class: "table table-sm table-borderless mb-2") do
        thead = tag.thead do
          tag.tr do
            tag.th("", class: "ps-0") +
              tag.th("Entry", class: "text-end") +
              tag.th("Exit", class: "text-end")
          end
        end

        tbody = tag.tbody do
          charge_rows = rows.map do |label, col|
            tag.tr do
              tag.td(label, class: "ps-0 text-muted") +
                tag.td(charge_value(entry_charge, col), class: "text-end") +
                tag.td(charge_value(exit_charge, col), class: "text-end")
            end
          end.join.html_safe

          total_row = tag.tr(class: "table-group-divider fw-semibold") do
            tag.td("Total", class: "ps-0") +
              tag.td(charge_value(entry_charge, :total), class: "text-end") +
              tag.td(charge_value(exit_charge, :total), class: "text-end")
          end

          charge_rows + total_row
        end

        thead + tbody
      end + pnl_summary(entry_order)
    end
  end

  def charge_value(charge, col)
    return "-" unless charge

    val = charge.public_send(col)
    val&.positive? ? number_with_precision(val, precision: 4) : "0"
  end

  def pnl_summary(entry_order)
    gross = entry_order.realized_pnl
    return "".html_safe unless gross

    net = entry_order.net_pnl
    total_charges = (entry_order.charge&.total || 0) + (entry_order.paired_order&.charge&.total || 0)

    css = ->(v) { v >= 0 ? "text-success" : "text-danger" }
    fmt = ->(v) { "#{ v >= 0 ? '+' : '' }#{number_with_precision(v, precision: 2)}" }

    tag.div(class: "border-top pt-2 mt-1") do
      tag.div(class: "d-flex justify-content-between") do
        tag.span("Gross P&L", class: "text-muted") +
          tag.span(fmt.call(gross), class: css.call(gross))
      end +
        tag.div(class: "d-flex justify-content-between") do
          tag.span("Total Charges", class: "text-muted") +
            tag.span("−#{number_with_precision(total_charges, precision: 2)}", class: "text-danger")
        end +
        tag.div(class: "d-flex justify-content-between fw-semibold") do
          tag.span("Net P&L") +
            tag.span(fmt.call(net || gross), class: css.call(net || gross))
        end
    end
  end
end
