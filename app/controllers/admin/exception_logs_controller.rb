# frozen_string_literal: true

class Admin::ExceptionLogsController < ApplicationController
  require_admin

  PER_PAGE = 50

  def index
    @page = [ params[:page].to_i, 1 ].max
    @filters = extract_filters

    scope = ExceptionLog.recent
    scope = apply_filters(scope, @filters)

    @total_count = scope.count
    @total_pages = (@total_count.to_f / PER_PAGE).ceil
    @exception_logs = scope.skip((@page - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def show
    @exception_log = ExceptionLog.find(params[:id])
  end

  private

  def extract_filters
    params.permit(:exception_class, :date_from, :date_to).to_h.symbolize_keys.compact_blank
  end

  def apply_filters(scope, filters)
    scope = scope.where(exception_class: filters[:exception_class]) if filters[:exception_class].present?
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
