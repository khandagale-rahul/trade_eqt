require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Zerodha::CandleFlushJob, type: :job do
  describe '#perform' do
    let(:redis_mock) { instance_double(Redis) }
    let(:bucket) { 1.minute.ago.beginning_of_minute.to_i }
    let(:pattern) { "zerodha_candle:1m:*:#{bucket}" }

    before do
      allow(TradeEqt).to receive(:redis).and_return(redis_mock)
      allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return([].each)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when there are candle keys in Redis' do
      let!(:instrument) { create(:instrument) }
      let!(:broker) { create(:instruments_broker, instrument: instrument, token: '12345') }
      let(:keys) { [ "zerodha_candle:1m:12345:#{bucket}" ] }
      let(:candle_data) { { 'o' => '100.5', 'h' => '101.0', 'l' => '99.5', 'c' => '100.0' } }

      before do
        allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
        allow(redis_mock).to receive(:hgetall).with(keys.first).and_return(candle_data)
      end

      it 'scans for candle keys matching the bucket pattern' do
        freeze_time do
          described_class.new.perform

          expect(redis_mock).to have_received(:scan_each).with(match: pattern)
        end
      end

      it 'retrieves candle data from Redis' do
        freeze_time do
          described_class.new.perform

          expect(redis_mock).to have_received(:hgetall).with(keys.first)
        end
      end

      it 'inserts candles into the database' do
        freeze_time do
          expect {
            described_class.new.perform
          }.to change(Instruments::HistoricalCandle, :count).by(1)
        end
      end

      it 'creates candles with correct attributes' do
        freeze_time do
          described_class.new.perform

          candle = Instruments::HistoricalCandle.last
          expect(candle.instrument_id).to eq(instrument.id)
          expect(candle.interval).to eq('minute')
          expect(candle.open.to_s).to eq('100.5')
          expect(candle.high.to_s).to eq('101.0')
          expect(candle.low.to_s).to eq('99.5')
          expect(candle.close.to_s).to eq('100.0')
        end
      end

      it 'sets the correct timestamp from bucket' do
        freeze_time do
          described_class.new.perform

          candle = Instruments::HistoricalCandle.last
          expect(candle.timestamp).to eq(Time.at(bucket))
        end
      end
    end

    context 'when there are multiple candle keys' do
      let!(:instrument1) { create(:instrument) }
      let!(:instrument2) { create(:instrument) }
      let!(:broker1) { create(:instruments_broker, instrument: instrument1, token: '11111') }
      let!(:broker2) { create(:instruments_broker, instrument: instrument2, token: '22222') }
      let(:keys) { [ "zerodha_candle:1m:11111:#{bucket}", "zerodha_candle:1m:22222:#{bucket}" ] }
      let(:candle_data1) { { 'o' => '100.0', 'h' => '105.0', 'l' => '98.0', 'c' => '103.0' } }
      let(:candle_data2) { { 'o' => '200.0', 'h' => '210.0', 'l' => '195.0', 'c' => '205.0' } }

      before do
        allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return(keys.each)
        allow(redis_mock).to receive(:hgetall).with(keys[0]).and_return(candle_data1)
        allow(redis_mock).to receive(:hgetall).with(keys[1]).and_return(candle_data2)
      end

      it 'inserts all candles into the database' do
        freeze_time do
          expect {
            described_class.new.perform
          }.to change(Instruments::HistoricalCandle, :count).by(2)
        end
      end
    end

    context 'when there are no candle keys in Redis' do
      before do
        allow(redis_mock).to receive(:scan_each).with(match: pattern).and_return([].each)
      end

      it 'does not insert any candles' do
        expect {
          described_class.new.perform
        }.not_to change(Instruments::HistoricalCandle, :count)
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
