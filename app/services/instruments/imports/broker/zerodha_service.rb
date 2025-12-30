class Instruments::Imports::Broker::ZerodhaService
  def initialize(api_key:, access_token:)
    @api_key = api_key
    @access_token = access_token
  end

  def import
    api_service = Zerodha::ApiService.new(api_key: @api_key, access_token: @access_token)
    api_service.instruments

    if api_service.response[:status] == "success"
      existing_instrument_symbols = Instrument.pluck(:symbol).sort
      csv_data = CSV.parse(api_service.response[:data], headers: :first_row)

      csv_data.each do |row|
        tradingsymbol = row["tradingsymbol"]
        next unless existing_instrument_symbols.include?(tradingsymbol)

        instrument = Instrument.find_by(symbol: tradingsymbol)

        if instrument
          create_instruments_exchange(instrument, row)
          create_instruments_broker(instrument, row)
        end
      end
    end

    nil
  end

  private

    def create_instruments_exchange(instrument, row)
      instruments_exchange = instrument.instruments_exchanges.find_or_initialize_by(
        exchange: row["exchange"].downcase
      )
      instruments_exchange.token = row["exchange_token"]
      instruments_exchange.lot_size = row["lot_size"]
      instruments_exchange.tick_size = row["tick_size"]
      instruments_exchange.save
    end

    def create_instruments_broker(instrument, row)
      instruments_broker = instrument.instruments_brokers.find_or_initialize_by(
        broker: "zerodha",
        exchange: row["exchange"].downcase
      )
      instruments_broker.token = row["instrument_token"]
      instruments_broker.save
    end
end
