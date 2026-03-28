class OrdersController < ApplicationController
  require_non_admin
  include Pagy::Backend

  def log
    order = current_user.orders.find(params[:id])

    # Always resolve to the root entry order so the full trade story is shown
    # regardless of whether the request came from the entry or exit/SL row.
    @entry_order = order.parent_order_id.nil? ? order : order.parent_order
    order_ids    = [ @entry_order.id ] + @entry_order.child_orders.pluck(:id)

    logs    = OrderLog.for_orders(order_ids).to_a
    @events = logs.flat_map(&:events).sort_by(&:occurred_at)

    render layout: false
  end

  def index
    @active_tab = params[:tab].in?(%w[today history]) ? params[:tab] : "today"
    @active_sub_tab = params[:sub_tab].in?(%w[all live simulation]) ? params[:sub_tab] : "all"

    base = current_user.orders
      .where(parent_order_id: nil)
      .includes(:charge, :instrument, :strategy, :parent_order, :child_orders)
      .order("orders.created_at desc")

    if @active_tab == "today"
      base = base.today
    else
      base = base.where("DATE(orders.created_at) < ?", Date.current)
    end

    base = case @active_sub_tab
    when "live"       then base.joins(:strategy).where(strategies: { status: "live" })
    when "simulation" then base.joins(:strategy).where(strategies: { status: "simulation" })
    else base
    end

    if @active_tab == "today"
      @orders = base
    else
      @pagy, @orders = pagy(base)
    end
  end
end
