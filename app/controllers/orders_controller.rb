class OrdersController < ApplicationController
  require_non_admin
  include Pagy::Backend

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
