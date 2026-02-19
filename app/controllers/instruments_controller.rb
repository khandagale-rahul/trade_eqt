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

  MODAL_CANDLE_LIMITS = {
    "5minute" => 100,
    "15minute" => 30,
    "day" => 60
  }.freeze

  before_action :find_instrument, only: [ :show, :chart ]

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
    @interval = CHART_INTERVALS.key?(params[:interval]) ? params[:interval] : "day"
    fetch_candle_data(@interval, CANDLE_LIMITS[@interval])
  end

  def chart
    @interval = CHART_INTERVALS.key?(params[:interval]) ? params[:interval] : "5minute"
    fetch_candle_data(@interval, MODAL_CANDLE_LIMITS[@interval])
    render layout: false
  end

  private

  def find_instrument
    @instrument = Instrument.find(params[:id])
  end

  def fetch_candle_data(interval, limit)
    @chart_intervals = CHART_INTERVALS
    candles = @instrument.historical_candles
      .where(interval: @interval)
      .order(timestamp: :asc)
      .last(limit)

    time_format = @interval == "day" ? "%-d %b %Y" : "%-d %b %H:%M"

    @candle_series = candles.map do |c|
      { x: c.timestamp.in_time_zone.strftime(time_format), y: [ c.open.to_f, c.high.to_f, c.low.to_f, c.close.to_f ] }
    end

    @volume_series = candles.map do |c|
      { x: c.timestamp.in_time_zone.strftime(time_format), y: c.volume }
    end
  end
end
