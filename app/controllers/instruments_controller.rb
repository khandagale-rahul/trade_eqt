class InstrumentsController < ApplicationController
  def index
    @pagy, @instruments = pagy(Instrument.available_for_trading.includes(:instruments_exchanges).order(name: :asc))
    @candle_data = MarketData::CandleLoaderService.call(
      instrument_ids: @instruments.map(&:id),
      dependencies: { [ "close", "day" ] => 0 }
    )

    @instrument_ltp_mapping = {}
    @instruments.each do |instrument|
      @instrument_ltp_mapping[instrument.id] = TechnicalIndicators::Ltp
        .new(instrument_id: instrument.id, data: @candle_data[instrument.id], context: { indicator_cache: {} })
        .value
    end
  end
end
