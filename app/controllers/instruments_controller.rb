class InstrumentsController < ApplicationController
  CHART_INTERVALS = {
    "5minute" => "5m",
    "15minute" => "15m",
    "day" => "D"
  }.freeze

  CANDLE_LIMITS = {
    "5minute" => 1500,
    "15minute" => 500,
    "day" => 120
  }.freeze

  def index
    @q = Instrument.available_for_trading.includes(:instruments_exchanges).ransack(params[:q])
    @q.sorts = "name asc" if @q.sorts.empty?
    @pagy, @instruments = pagy(@q.result)
    @candle_data = TradingEngine::CandleLoader.call(
      instrument_ids: @instruments.map(&:id),
      dependencies: { [ "close", "day" ] => 0 }
    )

    @instrument_ltp_mapping = {}
    @instruments.each do |instrument|
      @instrument_ltp_mapping[instrument.id] = TradingEngine::TechnicalIndicators::Ltp
        .new(instrument_id: instrument.id, data: @candle_data[instrument.id], context: { indicator_cache: {} })
        .value
    end
  end

  def show
    @instrument = Instrument.find(params[:id])
    @interval = CHART_INTERVALS.key?(params[:interval]) ? params[:interval] : "day"
    @chart_intervals = CHART_INTERVALS
    candles = @instrument.historical_candles
      .where(interval: @interval)
      .order(timestamp: :asc)
      .last(CANDLE_LIMITS[@interval])

    time_format = @interval == "day" ? "%-d %b %Y" : "%-d %b %H:%M"

    @candle_series = candles.map do |c|
      { x: c.timestamp.in_time_zone.strftime(time_format), y: [ c.open.to_f, c.high.to_f, c.low.to_f, c.close.to_f ] }
    end

    @volume_series = candles.map do |c|
      { x: c.timestamp.in_time_zone.strftime(time_format), y: c.volume }
    end
  end
end
