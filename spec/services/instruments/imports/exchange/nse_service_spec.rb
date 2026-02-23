require 'rails_helper'

RSpec.describe Instruments::Imports::Exchange::NseService do
  let(:csv_response) do
    <<~CSV
      SYMBOL,NAME OF COMPANY, SERIES, DATE OF LISTING, PAID UP VALUE, MARKET LOT, ISIN NUMBER, FACE VALUE
      RELIANCE,Reliance Industries Limited, EQ, 29-Nov-1995, 10, 1, INE002A01018, 10
      TCS,Tata Consultancy Services Limited, EQ, 25-Aug-2004, 1, 1, INE467B01029, 1
      TESTBE,Test BE Series Company, BE, 10-Jan-2020, 10, 1, INE123B01020, 10
    CSV
  end

  subject { described_class.new }

  describe '#import' do
    before do
      stub_request(:get, "https://nsearchives.nseindia.com/content/equities/EQUITY_L.csv")
        .with(headers: {
          'User-Agent' => 'Mozilla/5.0',
          'Accept' => 'text/csv',
          'Referer' => 'https://www.nseindia.com'
        })
        .to_return(status: 200, body: csv_response)
    end

    it 'creates new instruments' do
      expect {
        subject.import
      }.to change { Instrument.count }.by(2)
    end

    it 'sets correct symbol' do
      subject.import

      instrument = Instrument.find_by(isin: 'INE002A01018')
      expect(instrument.symbol).to eq('RELIANCE')
    end

    it 'sets correct name' do
      subject.import

      instrument = Instrument.find_by(isin: 'INE002A01018')
      expect(instrument.name).to eq('Reliance Industries Limited')
    end

    it 'uses ISIN as unique identifier' do
      subject.import

      expect(Instrument.where(isin: 'INE002A01018').count).to eq(1)
      expect(Instrument.where(isin: 'INE467B01029').count).to eq(1)
    end

    it 'only imports instruments with EQ series' do
      subject.import

      expect(Instrument.where(isin: 'INE002A01018').count).to eq(1)
      expect(Instrument.where(isin: 'INE467B01029').count).to eq(1)
      expect(Instrument.where(isin: 'INE123B01020').count).to eq(0)
    end

    it 'skips non-EQ series instruments' do
      expect {
        subject.import
      }.to change { Instrument.count }.by(2) # Only RELIANCE and TCS, not TESTBE
    end

    context 'when instrument already exists' do
      before do
        create(:instrument, isin: 'INE002A01018', symbol: 'OLD_SYMBOL', name: 'Old Name', exchange: :nse)
      end

      it 'updates existing instrument' do
        expect {
          subject.import
        }.to change { Instrument.count }.by(1)

        instrument = Instrument.find_by(isin: 'INE002A01018')
        expect(instrument.symbol).to eq('RELIANCE')
        expect(instrument.name).to eq('Reliance Industries Limited')
      end
    end

    context 'when API request fails' do
      before do
        stub_request(:get, "https://nsearchives.nseindia.com/content/equities/EQUITY_L.csv")
          .to_return(status: 500, body: 'Internal Server Error')
      end

      it 'raises an error' do
        expect { subject.import }.to raise_error(RestClient::InternalServerError)
      end
    end

    context 'when request times out' do
      before do
        stub_request(:get, "https://nsearchives.nseindia.com/content/equities/EQUITY_L.csv")
          .to_timeout
      end

      it 'raises a timeout error' do
        expect { subject.import }.to raise_error(RestClient::Exceptions::OpenTimeout)
      end
    end
  end
end
