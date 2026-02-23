class Instruments::Imports::Exchange::NseService
  def initialize
    @url = "https://nsearchives.nseindia.com/content/equities/EQUITY_L.csv"
  end

  def import
    CSV.parse(get_csv_data(@url), headers: true, strip: true) do |row|
      series = row[" SERIES"] || row["SERIES"]
      next unless series == "EQ"

      instrument = Instrument.find_or_initialize_by(isin: row["ISIN NUMBER"], exchange: :nse)

      instrument.symbol = row["SYMBOL"]
      instrument.name = row["NAME OF COMPANY"]
      instrument.save
    end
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
