# frozen_string_literal: true

class Admin::ReportsController < ApplicationController
  require_admin

  CANDLE_INTERVALS = %w[5minute 15minute day].freeze

  def missing_candles
    @date = params[:date]&.to_date || default_date
    @report = Reports::CandleGapsService.call(date: @date)
  end

  def candle_cache
    @instruments = Instrument.available_for_trading.order(:symbol)
    @active_tab = params[:tab].presence_in(CANDLE_INTERVALS) || CANDLE_INTERVALS.first

    return unless (@instrument = Instrument.find_by(id: params[:instrument_id]))

    results = TradeEqt.redis.pipelined do |pipe|
      CANDLE_INTERVALS.each do |interval|
        pipe.zrevrange("candles:#{interval}:#{@instrument.id}", 0, 99, withscores: true)
      end
      pipe.get("ltp:#{@instrument.id}")
    end

    @candles = CANDLE_INTERVALS.each_with_index.to_h do |interval, i|
      parsed = results[i].map do |member, score|
        data = JSON.parse(member)
        {
          timestamp: Time.zone.at(score.to_i),
          open: BigDecimal(data["o"].to_s),
          high: BigDecimal(data["h"].to_s),
          low: BigDecimal(data["l"].to_s),
          close: BigDecimal(data["c"].to_s)
        }
      end
      [ interval, parsed ]
    end

    @ltp = results[3]&.to_f
  end

  private

  def default_date
    TradingDay.open? ? Date.current : TradingDay.recent_trading_day
  end
end
