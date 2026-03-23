module Admin
  class PlansController < ApplicationController
    require_admin
    before_action :set_plan, only: %i[edit update]

    def index
      @plans = Plan.ordered
    end

    def new
      @plan = Plan.new
    end

    def create
      @plan = Plan.new(plan_params)

      if @plan.save
        redirect_to admin_plans_path, notice: "Plan was successfully created."
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit
    end

    def update
      if @plan.update(plan_params)
        redirect_to admin_plans_path, notice: "Plan was successfully updated."
      else
        render :edit, status: :unprocessable_content
      end
    end

    private

    def set_plan
      @plan = Plan.find(params[:id])
    end

    def plan_params
      params.require(:plan).permit(
        :name, :slug, :price, :billing_interval, :sort_order, :active,
        :max_strategies, :max_live_strategies, :max_simulation_strategies,
        :max_screeners, :max_api_configurations, :max_orders_per_day,
        :historical_data_days, :max_screener_scans, :max_screener_scan_interval,
        :notifications_enabled, :telegram_notifications_enabled,
        :email_notifications_enabled, :push_notifications_enabled
      )
    end
  end
end
