class Instruments::Imports::Broker::ZerodhaService
  def initialize(api_service:)
    @api_service = api_service
  end

  # https://zerodha.com/approved-securities/#tab-noncash_equity
  def import
    @api_service.instruments

    if @api_service.response[:status] == "success"
      instruments_by_symbol = Instrument.all.index_by(&:symbol)

      CSV.parse(@api_service.response[:data], headers: :first_row) do |row|
        instrument = instruments_by_symbol[row["tradingsymbol"]]
        next unless instrument

        create_instruments_exchange(instrument, row)
        create_instruments_broker(instrument, row)
      end

      @api_service = nil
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
    rescue => e
      error_details = { instrument_id: instrument.id, csv_row: row }
      Sentry.capture_exception(e, extra: error_details) if defined?(Sentry)
    end
end
