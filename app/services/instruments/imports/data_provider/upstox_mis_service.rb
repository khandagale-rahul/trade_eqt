class Instruments::Imports::DataProvider::UpstoxMisService
  BASE_URL = "https://assets.upstox.com/market-quote/instruments/exchange"

  def initialize(exchange: :nse)
    @exchange = exchange.to_s.upcase
    @url = "#{BASE_URL}/#{@exchange}_MIS.json.gz"
  end

  def import
    mis_eligible_isins = fetch_mis_eligible_isins
    update_instruments_eligibility(mis_eligible_isins)
  end

  private

  def fetch_mis_eligible_isins
    response = fetch_gzipped_json
    extract_isins(response)
  end

  def fetch_gzipped_json
    response = RestClient::Request.execute(
      method: :get,
      url: @url,
      headers: { user_agent: "Mozilla/5.0", accept: "application/gzip" },
      open_timeout: 10,
      read_timeout: 30
    )
    decompressed = Zlib::GzipReader.new(StringIO.new(response.body)).read
    JSON.parse(decompressed)
  end

  def extract_isins(instruments_data)
    instruments_data
      .select { |item| item["segment"] == "#{@exchange}_EQ" && item["instrument_type"] == "EQ" }
      .map { |item| item["isin"] }
      .compact
      .to_set
  end

  def update_instruments_eligibility(mis_eligible_isins)
    Instrument.update_all(mis_eligible: false)
    Instrument.where(isin: mis_eligible_isins.to_a).update_all(mis_eligible: true)
  end
end
