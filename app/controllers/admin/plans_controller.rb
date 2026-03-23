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
      permitted = params.require(:plan).permit(
        :name, :slug, :price, :billing_interval,
        :max_strategies, :max_screeners, :sort_order, :active,
        :features_text
      )
      features = permitted.delete(:features_text).to_s.split("\n").map(&:strip).reject(&:blank?)
      permitted.merge(features: features)
    end
  end
end
