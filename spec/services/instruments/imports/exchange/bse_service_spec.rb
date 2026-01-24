require 'rails_helper'

RSpec.describe Instruments::Imports::Exchange::BseService do
  let(:csv_response) do
    <<~CSV
      Scrip Code,Scrip Name,Status,Group,Face Value,ISIN No,Industry,Instrument,Sector Name,Sector Code,Security Id,Security Name
      500325,RELIANCE,Active,A,10,INE002A01018,REFINERIES,Equity,Energy,45,RELIANCE,Reliance Industries Limited
      532540,TCS,Active,A,1,INE467B01029,COMPUTERS - SOFTWARE,Equity,Information Technology,45,TCS,Tata Consultancy Services Limited
    CSV
  end

  subject { described_class.new }

  describe '#import' do
    before do
      stub_request(:get, "https://api.bseindia.com/BseIndiaAPI/api/LitsOfScripCSVDownload/w?segment=Equity&status=Active&Group=&Scripcode=")
        .with(headers: {
          'User-Agent' => 'Mozilla/5.0',
          'Referer' => 'https://www.bseindia.com/'
        })
        .to_return(status: 200, body: csv_response)
    end

    it 'creates new instruments' do
      expect {
        subject.import
      }.to change { Instrument.count }.by(2)
    end

    it 'sets correct symbol from Security Id' do
      subject.import

      instrument = Instrument.find_by(isin: 'INE002A01018')
      expect(instrument.symbol).to eq('RELIANCE')
    end

    it 'sets correct name from Security Name' do
      subject.import

      instrument = Instrument.find_by(isin: 'INE002A01018')
      expect(instrument.name).to eq('Reliance Industries Limited')
    end

    it 'uses ISIN as unique identifier' do
      subject.import

      expect(Instrument.where(isin: 'INE002A01018').count).to eq(1)
      expect(Instrument.where(isin: 'INE467B01029').count).to eq(1)
    end

    context 'when instrument already exists' do
      before do
        create(:instrument, isin: 'INE002A01018', symbol: 'OLD_SYMBOL', name: 'Old Name')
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
        stub_request(:get, "https://api.bseindia.com/BseIndiaAPI/api/LitsOfScripCSVDownload/w?segment=Equity&status=Active&Group=&Scripcode=")
          .to_return(status: 500, body: 'Internal Server Error')
      end

      it 'raises an error' do
        expect { subject.import }.to raise_error(RestClient::InternalServerError)
      end
    end

    context 'when request times out' do
      before do
        stub_request(:get, "https://api.bseindia.com/BseIndiaAPI/api/LitsOfScripCSVDownload/w?segment=Equity&status=Active&Group=&Scripcode=")
          .to_timeout
      end

      it 'raises a timeout error' do
        expect { subject.import }.to raise_error(RestClient::Exceptions::OpenTimeout)
      end
    end
  end
end
