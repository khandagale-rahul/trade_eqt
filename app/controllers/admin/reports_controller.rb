# frozen_string_literal: true

class Admin::ReportsController < ApplicationController
  require_admin

  def missing_candles
    @date = params[:date]&.to_date || default_date
    @report = Reports::CandleGapsService.call(date: @date)
  end

  private

  def default_date
    TradingDay.open? ? Date.current : TradingDay.recent_trading_day
  end
end
