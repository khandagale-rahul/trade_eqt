require 'rails_helper'

RSpec.describe Instruments::Imports::Broker::ZerodhaService do
  let(:api_service) { instance_double(Zerodha::ApiService) }
  let(:csv_data) do
    <<~CSV
      instrument_token,exchange_token,tradingsymbol,name,last_price,expiry,strike,tick_size,lot_size,instrument_type,segment,exchange
      123456,12345,RELIANCE,Reliance Industries,2500.0,,0.0,0.05,1,EQ,NSE,NSE
      234567,23456,TCS,Tata Consultancy,3500.0,,0.0,0.05,1,EQ,NSE,NSE
      345678,34567,RELIANCE,Reliance Industries BSE,2500.0,,0.0,0.05,1,EQ,BSE,BSE
    CSV
  end

  subject { described_class.new(api_service: api_service) }

  describe '#import' do
    context 'when API returns success' do
      let!(:instrument_reliance) { create(:instrument, symbol: 'RELIANCE', exchange: :nse) }
      let!(:instrument_tcs) { create(:instrument, symbol: 'TCS', exchange: :nse) }

      before do
        allow(api_service).to receive(:instruments)
        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: csv_data
        }.with_indifferent_access)
      end

      it 'updates zerodha_token on instrument directly' do
        subject.import

        instrument_reliance.reload
        expect(instrument_reliance.zerodha_token).to eq('123456')
      end

      it 'updates exchange_token on instrument directly' do
        subject.import

        instrument_reliance.reload
        expect(instrument_reliance.exchange_token).to eq('12345')
      end

      it 'updates lot_size on instrument directly' do
        subject.import

        instrument_reliance.reload
        expect(instrument_reliance.lot_size).to eq(1)
      end

      it 'updates tick_size on instrument directly' do
        subject.import

        instrument_reliance.reload
        expect(instrument_reliance.tick_size).to eq(0.05)
      end

      it 'skips BSE rows' do
        subject.import

        # BSE row for RELIANCE should not create a separate instrument or overwrite NSE token
        instrument_reliance.reload
        expect(instrument_reliance.zerodha_token).to eq('123456')
      end

      it 'skips instruments not in database' do
        csv_with_unknown = <<~CSV
          instrument_token,exchange_token,tradingsymbol,name,last_price,expiry,strike,tick_size,lot_size,instrument_type,segment,exchange
          999999,99999,UNKNOWN,Unknown Stock,100.0,,0.0,0.05,1,EQ,NSE,NSE
        CSV

        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: csv_with_unknown
        }.with_indifferent_access)

        expect { subject.import }.not_to change { Instrument.where.not(zerodha_token: nil).count }
      end

      it 'returns nil' do
        expect(subject.import).to be_nil
      end
    end

    context 'when API returns failure' do
      before do
        allow(api_service).to receive(:instruments)
        allow(api_service).to receive(:response).and_return({
          status: 'failed',
          message: 'API error'
        }.with_indifferent_access)
      end

      it 'does not update any instruments' do
        instrument = create(:instrument, symbol: 'RELIANCE', exchange: :nse)

        expect { subject.import }.not_to change { instrument.reload.zerodha_token }
      end

      it 'returns nil' do
        expect(subject.import).to be_nil
      end
    end

    context 'when updating existing data' do
      let!(:instrument) { create(:instrument, symbol: 'RELIANCE', exchange: :nse, zerodha_token: 'old_token') }

      before do
        allow(api_service).to receive(:instruments)
        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: csv_data
        }.with_indifferent_access)
      end

      it 'overwrites existing zerodha_token with new value' do
        subject.import

        instrument.reload
        expect(instrument.zerodha_token).to eq('123456')
      end
    end
  end
end
