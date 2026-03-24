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
    @q = Instrument.ransack({})
    search = params.dig(:q, :name_cont).presence
    @instruments = Instrument.available_for_trading.order(:name)
    @instruments = @instruments.where("name ILIKE :q OR symbol ILIKE :q", q: "%#{search}%") if search
    @pagy, @instruments = pagy(@instruments)
    @candle_data = TradingEngine::CandleLoader.call(
      instrument_ids: @instruments.map(&:id),
      dependencies: { [ "close", "day" ] => 1 }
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
    @instrument = Instrument.find_by!(public_uid: params[:id])
  end

  def fetch_candle_data(interval, limit)
    @chart_intervals = CHART_INTERVALS
    candles = @instrument.historical_candles
      .where(interval: @interval)
      .order(timestamp: :asc)
      .last(limit)

    @candle_series = candles.map do |c|
      { time: c.timestamp.to_i, open: c.open.to_f, high: c.high.to_f,
        low: c.low.to_f, close: c.close.to_f, volume: c.volume.to_f }
    end

    @indicator_series = Instruments::ChartIndicatorSeriesService.call(@candle_series)
  end
end
