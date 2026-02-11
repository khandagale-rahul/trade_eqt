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
      bulk_data = response.dig(:data, :candles).map do |candle|
        {
          instrument_id: @instrument.id,
          interval: INTERVAL_MAPPING[@interval],
          timestamp: candle[0],
          open: candle[1],
          high: candle[2],
          low: candle[3],
          close: candle[4],
          volume: candle[5],
          open_interest: candle[6],
          created_at: Time.zone.now,
          updated_at: Time.zone.now
        }
      end
      Instruments::HistoricalCandle.upsert_all(
        bulk_data,
        unique_by: [ :instrument_id, :interval, :timestamp ]
      ) unless bulk_data.empty?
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
