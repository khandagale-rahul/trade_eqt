require 'rails_helper'

RSpec.describe MarketData::Brokers::Zerodha::Tick::Manager do
  describe '.call' do
    let(:binary_data) { 'binary_tick_data' }
    let(:time) { Time.zone.now }

    it 'creates new instance and calls it' do
      handler = instance_double(described_class)
      allow(described_class).to receive(:new).with(binary_data, time).and_return(handler)
      allow(handler).to receive(:call)

      described_class.call(binary_data, time)

      expect(handler).to have_received(:call)
    end
  end

  describe '#call' do
    let(:time) { Time.zone.now }
    let(:ticks) do
      [
        { instrument_token: 123456, last_price: 100.0, mode: 'quote' },
        { instrument_token: 234567, last_price: 200.0, mode: 'quote' }
      ]
    end

    before do
      allow(MarketData::Brokers::Zerodha::Tick::Parser).to receive(:call).and_return(ticks)
      allow(MarketData::Core::StreamProducer).to receive(:publish_batch)
    end

    it 'parses binary data' do
      handler = described_class.new('binary_data', time)
      handler.call

      expect(MarketData::Brokers::Zerodha::Tick::Parser).to have_received(:call).with('binary_data')
    end

    it 'publishes normalized ticks to stream producer' do
      handler = described_class.new('binary_data', time)
      handler.call

      expected_ticks = ticks.map do |tick|
        { broker: :zerodha, instrument_token: tick[:instrument_token], last_price: tick[:last_price], mode: tick[:mode], ts: time.to_i }
      end
      expect(MarketData::Core::StreamProducer).to have_received(:publish_batch).with(expected_ticks)
    end

    context 'when no ticks are parsed' do
      before do
        allow(MarketData::Brokers::Zerodha::Tick::Parser).to receive(:call).and_return([])
      end

      it 'does not publish to stream producer' do
        handler = described_class.new('binary_data', time)
        handler.call

        expect(MarketData::Core::StreamProducer).not_to have_received(:publish_batch)
      end
    end

    context 'when ticks are nil' do
      before do
        allow(MarketData::Brokers::Zerodha::Tick::Parser).to receive(:call).and_return(nil)
      end

      it 'does not publish to stream producer' do
        handler = described_class.new('binary_data', time)
        handler.call

        expect(MarketData::Core::StreamProducer).not_to have_received(:publish_batch)
      end
    end
  end
end
