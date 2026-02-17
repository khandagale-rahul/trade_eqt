require 'rails_helper'

RSpec.describe Instruments::HistoricalCandles::ZerodhaImportService do
  let(:api_service) { instance_double(Zerodha::ApiService) }
  let(:instrument) { create(:instrument) }
  let!(:broker) { create(:instruments_broker, instrument: instrument, broker: 'zerodha', exchange: 'nse', token: '123456') }
  let(:from_timestamp) { Time.zone.local(2024, 1, 1) }
  let(:to_timestamp) { Time.zone.local(2024, 1, 31) }

  subject do
    described_class.new(
      api_service: api_service,
      instrument: instrument,
      instrument_token: '123456',
      interval: 'day',
      from_timestamp: from_timestamp,
      to_timestamp: to_timestamp,
      with_oi: false
    )
  end

  describe '#import' do
    context 'when API returns success' do
      let(:api_response) do
        {
          status: 'success',
          data: {
            candles: [
              [ '2024-01-02T00:00:00+0530', 100.0, 110.0, 95.0, 105.0, 1000000, 0 ],
              [ '2024-01-03T00:00:00+0530', 105.0, 115.0, 100.0, 112.0, 1200000, 0 ]
            ]
          }
        }.with_indifferent_access
      end

      before do
        allow(api_service).to receive(:historical_data)
        allow(api_service).to receive(:response).and_return(api_response)
      end

      it 'creates historical candle records' do
        expect {
          subject.import
        }.to change { Instruments::HistoricalCandle.count }.by(2)
      end

      it 'sets correct candle data' do
        subject.import

        candle = Instruments::HistoricalCandle.first
        expect(candle.instrument_id).to eq(instrument.id)
        expect(candle.interval).to eq('day')
        expect(candle.open).to eq(100.0)
        expect(candle.high).to eq(110.0)
        expect(candle.low).to eq(95.0)
        expect(candle.close).to eq(105.0)
        expect(candle.volume).to eq(1000000)
      end

      it 'calls API with correct parameters' do
        expect(api_service).to receive(:historical_data).with(
          instrument_token: '123456',
          interval: 'day',
          from: from_timestamp,
          to: to_timestamp,
          oi: 0
        )

        subject.import
      end

      it 'returns nil' do
        expect(subject.import).to be_nil
      end

      context 'when candle already exists' do
        let!(:existing_candle) do
          create(:instruments_historical_candle,
            instrument: instrument,
            interval: 'day',
            timestamp: '2024-01-02T00:00:00+0530',
            open: 50.0,
            high: 55.0,
            low: 45.0,
            close: 52.0,
            volume: 500000
          )
        end

        it 'does not create a duplicate record' do
          expect {
            subject.import
          }.to change { Instruments::HistoricalCandle.count }.by(1) # Only 1 new record (Jan 3), not 2
        end

        it 'updates the existing candle with new data' do
          subject.import

          existing_candle.reload
          expect(existing_candle.open).to eq(100.0)
          expect(existing_candle.high).to eq(110.0)
          expect(existing_candle.low).to eq(95.0)
          expect(existing_candle.close).to eq(105.0)
          expect(existing_candle.volume).to eq(1000000)
        end
      end
    end

    context 'when API returns failure' do
      before do
        allow(api_service).to receive(:historical_data)
        allow(api_service).to receive(:response).and_return({
          status: 'failed',
          message: 'API error'
        }.with_indifferent_access)
      end

      it 'does not create any records' do
        expect {
          subject.import
        }.not_to change { Instruments::HistoricalCandle.count }
      end
    end

    context 'when instrument has no broker token' do
      subject do
        described_class.new(
          api_service: api_service,
          instrument: instrument,
          instrument_token: nil,
          interval: 'day',
          from_timestamp: from_timestamp,
          to_timestamp: to_timestamp,
          with_oi: false
        )
      end

      it 'does not call API' do
        expect(api_service).not_to receive(:historical_data)
        subject.import
      end

      it 'returns nil' do
        expect(subject.import).to be_nil
      end
    end

    context 'with different intervals' do
      %w[minute 3minute 5minute 10minute 15minute 30minute 60minute day].each do |interval|
        it "supports #{interval} interval" do
          service = described_class.new(
            api_service: api_service,
            instrument: instrument,
            instrument_token: '123456',
            interval: interval,
            from_timestamp: from_timestamp,
            to_timestamp: to_timestamp
          )

          allow(api_service).to receive(:historical_data)
          allow(api_service).to receive(:response).and_return({
            status: 'success',
            data: { candles: [] }
          }.with_indifferent_access)

          expect(api_service).to receive(:historical_data).with(
            hash_including(interval: interval)
          )

          service.import
        end
      end
    end

    context 'with open interest flag' do
      subject do
        described_class.new(
          api_service: api_service,
          instrument: instrument,
          instrument_token: '123456',
          interval: 'day',
          from_timestamp: from_timestamp,
          to_timestamp: to_timestamp,
          with_oi: true
        )
      end

      it 'passes oi flag to API' do
        allow(api_service).to receive(:historical_data)
        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: { candles: [] }
        }.with_indifferent_access)

        expect(api_service).to receive(:historical_data).with(
          hash_including(oi: 1)
        )

        subject.import
      end
    end

    context 'when instrument has BSE broker token only' do
      before do
        broker.update!(exchange: 'bse')
      end

      it 'uses BSE token' do
        allow(api_service).to receive(:historical_data)
        allow(api_service).to receive(:response).and_return({
          status: 'success',
          data: { candles: [] }
        }.with_indifferent_access)

        expect(api_service).to receive(:historical_data).with(
          hash_including(instrument_token: '123456')
        )

        subject.import
      end
    end
  end
end
