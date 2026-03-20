class Instruments::Imports::Exchange::NseService
  # RE = Rights Entitlement (temporary during rights issues)
  # W  = When Issued (pre-listing, short-lived)
  TEMPORARY_SERIES = %w[RE W].freeze

  def initialize
    @url = "https://nsearchives.nseindia.com/content/equities/EQUITY_L.csv"
  end

  def import
    seen_isins = []

    CSV.parse(get_csv_data(@url), headers: true, strip: true) do |row|
      series = row[" SERIES"] || row["SERIES"]
      symbol = row["SYMBOL"].to_s.strip
      next if TEMPORARY_SERIES.include?(series) || symbol.end_with?("-RE")

      isin   = row["ISIN NUMBER"].to_s.strip
      name   = row["NAME OF COMPANY"].to_s.strip

      seen_isins << isin

      # First try by ISIN; if not found (ISIN changed), fall back to symbol so
      # we update the existing record instead of creating a duplicate.
      instrument = Instrument.find_by(isin: isin, exchange: :nse) ||
                   Instrument.find_or_initialize_by(symbol: symbol, exchange: :nse)

      instrument.isin         = isin
      instrument.symbol       = symbol
      instrument.name         = name
      instrument.status       = :active
      instrument.mis_eligible = (series == "EQ")
      instrument.save
    rescue => e
      Sentry.capture_exception(e, extra: { isin: isin, symbol: symbol }) if defined?(Sentry)
    end

    # Deactivate instruments that no longer appear in the NSE master list
    Instrument.where(exchange: :nse).where.not(isin: seen_isins).update_all(status: :inactive)
  end

  private

    def get_csv_data(url)
      response = RestClient::Request.execute(
        method: :get,
        url: url,
        headers: {
          user_agent: "Mozilla/5.0",
          accept: "text/csv",
          referer: "https://www.nseindia.com"
        },
        open_timeout: 5,  # seconds
        read_timeout: 10 # seconds
      )
      response.body
    end
end
