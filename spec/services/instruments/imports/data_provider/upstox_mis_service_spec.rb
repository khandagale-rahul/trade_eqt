require "rails_helper"

RSpec.describe Instruments::Imports::DataProvider::UpstoxMisService do
  let(:json_data) do
    [
      {
        "segment" => "NSE_EQ",
        "name" => "RELIANCE INDUSTRIES",
        "exchange" => "NSE",
        "isin" => "INE002A01018",
        "instrument_type" => "EQ",
        "instrument_key" => "NSE_EQ|INE002A01018",
        "lot_size" => 1,
        "freeze_quantity" => 100000.0,
        "exchange_token" => "2885",
        "tick_size" => 5.0,
        "trading_symbol" => "RELIANCE",
        "short_name" => "RELIANCE",
        "security_type" => "NORMAL"
      },
      {
        "segment" => "NSE_EQ",
        "name" => "TCS LIMITED",
        "exchange" => "NSE",
        "isin" => "INE467B01029",
        "instrument_type" => "EQ",
        "instrument_key" => "NSE_EQ|INE467B01029",
        "lot_size" => 1,
        "freeze_quantity" => 100000.0,
        "exchange_token" => "11536",
        "tick_size" => 5.0,
        "trading_symbol" => "TCS",
        "short_name" => "TCS",
        "security_type" => "NORMAL"
      },
      {
        "segment" => "NSE_FO",
        "name" => "RELIANCE FUT",
        "exchange" => "NSE",
        "isin" => "",
        "instrument_type" => "FUT",
        "instrument_key" => "NSE_FO|RELIANCE25JANFUT",
        "lot_size" => 250,
        "freeze_quantity" => 100000.0,
        "exchange_token" => "99999",
        "tick_size" => 5.0,
        "trading_symbol" => "RELIANCE25JANFUT",
        "short_name" => "RELIANCE",
        "security_type" => "NORMAL"
      }
    ]
  end

  let(:gzipped_data) do
    io = StringIO.new
    gz = Zlib::GzipWriter.new(io)
    gz.write(json_data.to_json)
    gz.close
    io.string
  end

  subject { described_class.new(exchange: :nse) }

  describe "#import" do
    before do
      stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
        .with(headers: {
          "User-Agent" => "Mozilla/5.0",
          "Accept" => "application/gzip"
        })
        .to_return(status: 200, body: gzipped_data)
    end

    context "with existing instruments" do
      let!(:reliance) { create(:instrument, isin: "INE002A01018", symbol: "RELIANCE", mis_eligible: false) }
      let!(:tcs) { create(:instrument, isin: "INE467B01029", symbol: "TCS", mis_eligible: false) }
      let!(:hdfc) { create(:instrument, isin: "INE040A01034", symbol: "HDFC", mis_eligible: true) }

      it "marks instruments in MIS list as eligible" do
        subject.import

        expect(reliance.reload.mis_eligible).to be true
        expect(tcs.reload.mis_eligible).to be true
      end

      it "marks instruments not in MIS list as ineligible" do
        subject.import

        expect(hdfc.reload.mis_eligible).to be false
      end

      it "ignores non-EQ segments (futures, options)" do
        subject.import

        expect(Instrument.mis_eligible.count).to eq(2)
      end
    end

    context "with no matching instruments in database" do
      it "does not raise an error" do
        expect { subject.import }.not_to raise_error
      end

      it "does not create new instruments" do
        expect { subject.import }.not_to change { Instrument.count }
      end
    end

    context "when API request fails" do
      before do
        stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
          .to_return(status: 500, body: "Internal Server Error")
      end

      it "raises an error" do
        expect { subject.import }.to raise_error(RestClient::InternalServerError)
      end
    end

    context "when response is not valid gzip" do
      before do
        stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
          .to_return(status: 200, body: "not gzipped data")
      end

      it "raises a Zlib error" do
        expect { subject.import }.to raise_error(Zlib::GzipFile::Error)
      end
    end

    context "when response is not valid JSON" do
      let(:invalid_gzipped_data) do
        io = StringIO.new
        gz = Zlib::GzipWriter.new(io)
        gz.write("not valid json {")
        gz.close
        io.string
      end

      before do
        stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
          .to_return(status: 200, body: invalid_gzipped_data)
      end

      it "raises a JSON parse error" do
        expect { subject.import }.to raise_error(JSON::ParserError)
      end
    end

    context "when request times out" do
      before do
        stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
          .to_timeout
      end

      it "raises a timeout error" do
        expect { subject.import }.to raise_error(RestClient::Exceptions::OpenTimeout)
      end
    end
  end

  describe "exchange parameter" do
    it "uses NSE by default" do
      service = described_class.new
      stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
        .to_return(status: 200, body: gzipped_data)

      service.import

      expect(WebMock).to have_requested(:get, "https://assets.upstox.com/market-quote/instruments/exchange/NSE_MIS.json.gz")
    end

    it "accepts BSE as exchange parameter" do
      service = described_class.new(exchange: :bse)
      bse_json = json_data.map { |item| item.merge("segment" => "BSE_EQ") }
      bse_gzipped = StringIO.new.tap do |io|
        gz = Zlib::GzipWriter.new(io)
        gz.write(bse_json.to_json)
        gz.close
      end.string

      stub_request(:get, "https://assets.upstox.com/market-quote/instruments/exchange/BSE_MIS.json.gz")
        .to_return(status: 200, body: bse_gzipped)

      service.import

      expect(WebMock).to have_requested(:get, "https://assets.upstox.com/market-quote/instruments/exchange/BSE_MIS.json.gz")
    end
  end
end
