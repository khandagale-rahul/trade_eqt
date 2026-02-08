module OrdersHelper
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
      tag.span("BUY", class: "badge bg-success")
    else
      tag.span("SELL", class: "badge bg-danger")
    end
  end

  def quantity_display(order)
    "#{order.filled_quantity || 0}/#{order.quantity}"
  end

  def pnl_display(entry_order)
    pnl = entry_order.realized_pnl
    return "-" if pnl.nil?

    css_class = pnl >= 0 ? "text-success" : "text-danger"
    prefix = pnl >= 0 ? "+" : ""
    tag.span("#{prefix}#{number_with_precision(pnl, precision: 2)}", class: css_class)
  end

  def order_time_display(order)
    time = order.placed_at || order.created_at
    time.strftime("%H:%M:%S")
  end

  def price_display(price)
    price&.positive? ? number_with_precision(price, precision: 2) : "-"
  end
end
