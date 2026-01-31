class InstrumentsController < ApplicationController
  def index
    @instruments = Instrument.available_for_trading.includes(:instruments_exchanges).order(name: :asc)
    @candle_data = MarketData::CandleLoaderService.call(
      instrument_ids: @instruments.ids,
      dependencies: { [ "close", "day" ] => 0 }
    )

    @instrument_ltp_mapping = {}
    @instruments.ids.map do |instrument_id|
      @instrument_ltp_mapping[instrument_id] = TechnicalIndicators::Ltp
        .new(instrument_id: instrument_id, data: @candle_data[instrument_id], context: { indicator_cache: {} })
        .value
    end
  end
end
