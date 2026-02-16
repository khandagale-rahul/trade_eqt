require 'rails_helper'

RSpec.describe MarketData::Core::StreamProducer do
  describe '.publish_batch' do
    let(:ticks) do
      [
        { broker: :zerodha, instrument_token: 123456, last_price: 2500.50, mode: 'quote', ts: Time.zone.now.to_i },
        { broker: :zerodha, instrument_token: 234567, last_price: 3500.75, mode: 'quote', ts: Time.zone.now.to_i }
      ]
    end

    it 'publishes ticks to Redis stream' do
      redis_mock = instance_double(Redis)
      pipeline_mock = double('pipeline')

      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow(redis_mock).to receive(:pipelined).and_yield(pipeline_mock)

      expect(pipeline_mock).to receive(:xadd).with(
        'stream:ticks',
        hash_including(instrument_token: 123456, last_price: 2500.50)
      )

      expect(pipeline_mock).to receive(:xadd).with(
        'stream:ticks',
        hash_including(instrument_token: 234567, last_price: 3500.75)
      )

      described_class.publish_batch(ticks)
    end

    it 'includes broker and timestamp in published data' do
      redis_mock = instance_double(Redis)
      pipeline_mock = double('pipeline')

      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow(redis_mock).to receive(:pipelined).and_yield(pipeline_mock)

      expect(pipeline_mock).to receive(:xadd).with(
        'stream:ticks',
        hash_including(broker: :zerodha, ts: an_instance_of(Integer))
      ).twice

      described_class.publish_batch(ticks)
    end

    it 'uses pipelining for batch efficiency' do
      redis_mock = instance_double(Redis)

      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)

      expect(redis_mock).to receive(:pipelined).once

      described_class.publish_batch(ticks)
    end
  end
end
