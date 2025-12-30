class Instruments::Imports::Exchange::BseService
  def initialize
    @url = "https://api.bseindia.com/BseIndiaAPI/api/LitsOfScripCSVDownload/w?segment=Equity&status=Active&Group=&Scripcode="
  end

  def import
    CSV.parse(get_csv_data, headers: true, strip: true) do |row|
      instrument = Instrument.find_or_initialize_by(isin: row["ISIN No"])

      instrument.name = row["Security Name"]
      instrument.symbol = row["Security Id"]
      instrument.save
    end
  end

  private

    def get_csv_data
      response = RestClient::Request.execute(
        method: :get,
        url: @url,
        headers: {
          user_agent: "Mozilla/5.0",
          referer: "https://www.bseindia.com/"
        },
        open_timeout: 5,
        read_timeout: 10
      )
      response.body
    end
end
