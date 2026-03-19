class Instruments::Imports::DataProvider::NseIndexImporterService
  LINK_MAPPING = {
    "Nifty 50" => "https://www.niftyindices.com/IndexConstituent/ind_nifty50list.csv",
    "Nifty 50 Next" => "https://www.niftyindices.com/IndexConstituent/ind_niftynext50list.csv",
    "Nifty 100" => "https://www.niftyindices.com/IndexConstituent/ind_nifty100list.csv",
    "Nifty 750 Total market" => "https://www.niftyindices.com/IndexConstituent/ind_niftytotalmarket_list.csv",
    "Nifty 500 MultiCap" => "https://www.niftyindices.com/IndexConstituent/ind_nifty500Multicap502525_list.csv",
    "Nifty 500 LargeMidSmall" => "https://www.niftyindices.com/IndexConstituent/ind_nifty500LargeMidSmallEqualCapWeighted_list.csv",
    "Nifty 50 MidCap" => "https://www.niftyindices.com/IndexConstituent/ind_niftymidcap50list.csv",
    "Nifty 50 MidCapSelect" => "https://www.niftyindices.com/IndexConstituent/ind_niftymidcapselect_list.csv",
    "Nifty MidCap Select" => "https://www.niftyindices.com/IndexConstituent/ind_niftymidcap100list.csv",
    "Nifty 500 Small Cap" => "https://www.niftyindices.com/IndexConstituent/ind_NiftySmallcap500_list.csv",
    "Nifty 250 Small Cap" => "https://www.niftyindices.com/IndexConstituent/ind_niftysmallcap250list.csv",
    "Nifty 50 Small Cap" => "https://www.niftyindices.com/IndexConstituent/ind_niftysmallcap50list.csv",
    "Nifty 100 Small Cap" => "https://www.niftyindices.com/IndexConstituent/ind_niftysmallcap100list.csv",
    "Nifty 250 MicroCap" => "https://www.niftyindices.com/IndexConstituent/ind_niftymicrocap250_list.csv",
    "Nifty 250 Large MidCap" => "https://www.niftyindices.com/IndexConstituent/ind_niftylargemidcap250list.csv",
    "Nifty 400 MidSmallCap 50:50" => "https://www.niftyindices.com/IndexConstituent/ind_NiftyMidSmallcap4005050_list.csv",
    "Nifty 150 India FPI" => "https://www.niftyindices.com/IndexConstituent/ind_niftyIndiaFPI150_list.csv",
    "Nifty 200" => "https://www.niftyindices.com/IndexConstituent/ind_nifty200list.csv",
    "Nifty 500" => "https://www.niftyindices.com/IndexConstituent/ind_nifty500list.csv",
    "Nifty 150 MidCap" => "https://www.niftyindices.com/IndexConstituent/ind_niftymidcap150list.csv",
    "Nifty 400 MidSmallCap" => "https://www.niftyindices.com/IndexConstituent/ind_niftymidsmallcap400list.csv"
  }.freeze

  def self.call
    new.import
  end

  def import
    LINK_MAPPING.each do |title, url|
      import_index(title, url)
      sleep(1)
    end
  end

  private

  def import_index(title, url)
    csv_data = get_csv_data(title, url)
    return unless csv_data

    market_index = MarketIndex.nse.find_or_create_by!(title: title)

    current_instrument_ids = []

    CSV.parse(csv_data, headers: true, strip: true) do |row|
      isin = row["ISIN Code"]&.strip

      instrument = Instrument.nse.find_by(isin: isin) if isin
      next unless instrument

      record = MarketIndices::Instrument.find_or_create_by!(
        market_index: market_index,
        instrument: instrument
      )
      current_instrument_ids << record.instrument_id
    end

    market_index.market_indices_instruments.where.not(instrument_id: current_instrument_ids).delete_all
  end

  def get_csv_data(title, url)
    response = RestClient::Request.execute(
      method: :get,
      url: url,
      headers: {
        user_agent: "Mozilla/5.0"
      },
      open_timeout: 5,  # seconds
      read_timeout: 10 # seconds
    )
    response.body
  rescue RestClient::Exception, SocketError, Errno::ECONNREFUSED, Timeout::Error => e
    Sentry.capture_exception(e, extra: { index: title, url: url })
    Rails.logger.error("NseIndexImporterService: failed to fetch '#{title}': #{e.message}")
    nil
  end
end
