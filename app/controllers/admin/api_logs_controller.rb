# frozen_string_literal: true

class Admin::ApiLogsController < ApplicationController
  require_admin

  PER_PAGE = 50

  def index
    @page = [ params[:page].to_i, 1 ].max
    @filters = extract_filters

    scope = ApiLog.recent
    scope = apply_filters(scope, @filters)

    @total_count = scope.count
    @total_pages = (@total_count.to_f / PER_PAGE).ceil
    @api_logs = scope.skip((@page - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def show
    @api_log = ApiLog.find(params[:id])

    @user = User.find_by(id: @api_log.user_id) if @api_log.user_id.present?
    @strategy = Strategy.find_by(id: @api_log.strategy_id) if @api_log.strategy_id.present?
    @order = Order.find_by(id: @api_log.order_id) if @api_log.order_id.present?
  end

  private

  def extract_filters
    params.permit(
      :direction, :endpoint, :log_level, :user_id, :order_id,
      :strategy_id, :correlation_id, :date_from, :date_to
    ).to_h.symbolize_keys.compact_blank
  end

  def apply_filters(scope, filters)
    scope = scope.where(direction: filters[:direction]) if filters[:direction].present?
    scope = scope.where(endpoint: filters[:endpoint]) if filters[:endpoint].present?
    scope = scope.where(log_level: filters[:log_level]) if filters[:log_level].present?
    scope = scope.where(user_id: filters[:user_id].to_i) if filters[:user_id].present?
    scope = scope.where(order_id: filters[:order_id].to_i) if filters[:order_id].present?
    scope = scope.where(strategy_id: filters[:strategy_id].to_i) if filters[:strategy_id].present?
    scope = scope.where(correlation_id: filters[:correlation_id]) if filters[:correlation_id].present?
    scope = scope.date_range(parse_date(filters[:date_from]), parse_date(filters[:date_to], end_of_day: true))
    scope
  end

  def parse_date(value, end_of_day: false)
    return nil if value.blank?

    date = Date.parse(value)
    end_of_day ? date.end_of_day : date.beginning_of_day
  rescue Date::Error
    nil
  end
end
