module Plannable
  extend ActiveSupport::Concern

  def can_create_strategy?
    plan = current_plan
    return true if plan.unlimited_strategies?
    strategies.count < plan.max_strategies
  end

  def can_create_screener?
    plan = current_plan
    return true if plan.unlimited_screeners?
    screeners.count < plan.max_screeners
  end

  def on_free_plan?
    current_plan.slug == "free"
  end

  def on_plan?(slug)
    current_plan.slug == slug.to_s
  end
end
