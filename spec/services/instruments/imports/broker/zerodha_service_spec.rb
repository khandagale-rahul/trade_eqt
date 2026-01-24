require 'rails_helper'

RSpec.describe Instruments::Imports::Broker::ZerodhaService do
  let(:api_service) { instance_double(Zerodha::ApiService) }
  let(:csv_data) do
    <<~CSV
      instrument_token,exchange_token,tradingsymbol,name,last_price,expiry,strike,tick_size,lot_size,instrument_type,segment,exchange
      123456,12345,RELIANCE,Reliance Industries,2500.0,,0.0,0.05,1,EQ,NSE,NSE
      234567,23456,TCS,Tata Consultancy,3500.0,,0.0,0.05,1,EQ,NSE,NSE
    CSV
  end

  subject { described_class.new(api_service: api_service) }

  describe '#import' do
    context 'when API returns success' do
      let!(:instrument_reliance) { create(:instrument, symbol: 'RELIANCE') }
      let!(:instrument_tcs) { create(:instrument, symbol: 'TCS') }

      before do
        allow(api_service).to receive(:instruments)
        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: csv_data
        }.with_indifferent_access)
      end

      it 'creates instruments_exchange records' do
        expect {
          subject.import
        }.to change { Instruments::Exchange.count }.by(2)
      end

      it 'creates instruments_broker records' do
        expect {
          subject.import
        }.to change { Instruments::Broker.count }.by(2)
      end

      it 'sets correct exchange data' do
        subject.import

        exchange = instrument_reliance.instruments_exchanges.find_by(exchange: 'nse')
        expect(exchange.token).to eq('12345')
        expect(exchange.lot_size).to eq(1)
        expect(exchange.tick_size).to eq(0.05)
      end

      it 'sets correct broker data' do
        subject.import

        broker = instrument_reliance.instruments_brokers.find_by(broker: 'zerodha', exchange: 'nse')
        expect(broker.token).to eq('123456')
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

        expect {
          subject.import
        }.not_to change { Instruments::Broker.count }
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

      it 'does not create any records' do
        expect {
          subject.import
        }.not_to change { Instruments::Broker.count }
      end

      it 'returns nil' do
        expect(subject.import).to be_nil
      end
    end

    context 'when updating existing records' do
      let!(:instrument) { create(:instrument, symbol: 'RELIANCE') }
      let!(:existing_exchange) do
        create(:instruments_exchange, instrument: instrument, exchange: 'nse', token: 'old_token')
      end

      before do
        allow(api_service).to receive(:instruments)
        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: csv_data
        }.with_indifferent_access)
      end

      it 'updates existing exchange records' do
        subject.import

        existing_exchange.reload
        expect(existing_exchange.token).to eq('12345')
      end
    end
  end
end
