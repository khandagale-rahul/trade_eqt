class Instruments::Imports::Broker::ZerodhaService
  def initialize(api_service:)
    @api_service = api_service
  end

  NSE_SEGMENT_SUFFIXES = /-(BE|BL|N|W|SM|ST)\z/

  def import
    @api_service.instruments

    if @api_service.response[:status] == "success"
      instruments_by_symbol = Instrument.where(exchange: :nse).index_by(&:symbol)

      CSV.parse(@api_service.response[:data], headers: :first_row) do |row|
        next unless row["exchange"] == "NSE"

        tradingsymbol = row["tradingsymbol"].to_s
        next if tradingsymbol.match?(/-RE\z/)

        instrument = instruments_by_symbol[tradingsymbol] ||
                     instruments_by_symbol[tradingsymbol.sub(NSE_SEGMENT_SUFFIXES, "")]
        next unless instrument

        instrument.update(
          zerodha_token:  row["instrument_token"],
          exchange_token: row["exchange_token"],
          lot_size:       row["lot_size"],
          tick_size:      row["tick_size"]
        )
      rescue => e
        Sentry.capture_exception(e, extra: { instrument_id: instrument&.id, csv_row: row }) if defined?(Sentry)
      end

      @api_service = nil
    end

    nil
  end
end
