class DashboardController < ApplicationController
  def index
    @api_configurations = current_user.api_configurations.order(created_at: :desc)
    @live_strategies = current_user.strategies.where(status: :live)
    @simulation_strategies = current_user.strategies.where(status: :simulation)
    @today_orders = current_user.orders.today.includes(:charge, :instrument, :strategy, :parent_order).where(parent_order_id: nil)
                                 .order(created_at: :desc).limit(5)
  end
end
