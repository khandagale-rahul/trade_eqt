class OrdersController < ApplicationController
  require_non_admin
  include Pagy::Backend

  def index
    @active_tab = params[:tab].in?(%w[today history]) ? params[:tab] : "today"

    base = current_user.orders
      .where(parent_order_id: nil)
      .includes(:child_orders, :instrument, :strategy)
      .order(created_at: :desc)

    if @active_tab == "today"
      @orders = base.today
    else
      @pagy, @orders = pagy(base.where("DATE(orders.created_at) < ?", Date.current))
    end
  end
end
