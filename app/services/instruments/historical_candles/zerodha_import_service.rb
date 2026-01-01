class Instruments::HistoricalCandles::ZerodhaImportService
  INTERVAL_MAPPING = {
    "minute" => "minute",
    "3minute" => "3minute",
    "5minute" => "5minute",
    "10minute" => "10minute",
    "15minute" => "15minute",
    "30minute" => "30minute",
    "60minute" => "60minute",
    "day" => "day"
  }.freeze

  def initialize(api_service:, instrument:, interval:, from_timestamp:, to_timestamp:, with_oi: false)
    @api_service = api_service
    @instrument = instrument
    @interval = interval
    @from_timestamp = from_timestamp
    @to_timestamp = to_timestamp
    @with_oi = with_oi
  end

  def import
    response = fetch_candles

    if response && response[:status] == "success"
      response.dig(:data, :candles).each do |candle|
        historical_candle = Instruments::HistoricalCandle.find_or_initialize_by(
          instrument_id: @instrument.id,
          interval: INTERVAL_MAPPING[@interval],
          timestamp: candle[0]
        )
        historical_candle.open = candle[1]
        historical_candle.high = candle[2]
        historical_candle.low = candle[3]
        historical_candle.close = candle[4]
        historical_candle.volume = candle[5]
        historical_candle.open_interest = candle[6]
        historical_candle.save
      end
    end
    nil
  end

  private

  def instrument_token
    instruments_broker = @instrument.instruments_brokers.nse.find_by(broker: "zerodha") ||
      @instrument.instruments_brokers.bse.find_by(broker: "zerodha")
    instruments_broker&.token
  end

  def fetch_candles
    return if instrument_token.nil?

    @api_service.historical_data(
      instrument_token: instrument_token,
      interval: INTERVAL_MAPPING[@interval],
      from: @from_timestamp,
      to: @to_timestamp,
      oi: @with_oi ? 1 : 0
    )
    @api_service.response
  end
end
