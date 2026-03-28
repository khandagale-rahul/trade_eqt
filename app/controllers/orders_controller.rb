class OrdersController < ApplicationController
  require_non_admin
  include Pagy::Backend

  def index
    @filters = filter_params
    @strategies = current_user.strategies.order(:name)

    base = current_user.orders
      .where(parent_order_id: nil)
      .includes(:charge, :instrument, :strategy, :parent_order, :child_orders)
      .order("orders.created_at desc")

    base = apply_filters(base)

    @pagy, @orders = pagy(base)
  end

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

  private

  def filter_params
    params.permit(:date_from, :date_to, :status, :side, :mode, :strategy_id).to_h.symbolize_keys
  end

  def apply_filters(scope)
    @filters[:date_from] ||= Date.current
    @filters[:date_to] ||= Date.current

    scope = scope.where("DATE(orders.created_at) >= ?", @filters[:date_from])
    scope = scope.where("DATE(orders.created_at) <= ?", @filters[:date_to])

    case @filters[:status]
    when "active"    then scope = scope.active
    when "completed" then scope = scope.completed
    when "failed"    then scope = scope.failed
    end

    if @filters[:side].present?
      scope = scope.where(transaction_type: @filters[:side])
    end

    if @filters[:mode].present?
      scope = scope.joins(:strategy).where(strategies: { status: @filters[:mode] })
    end

    if @filters[:strategy_id].present?
      scope = scope.where(strategy_id: @filters[:strategy_id])
    end

    scope
  end
end
