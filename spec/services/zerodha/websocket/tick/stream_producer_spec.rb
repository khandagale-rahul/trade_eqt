require 'rails_helper'

RSpec.describe Zerodha::Websocket::Tick::StreamProducer do
  describe '.publish_batch' do
    let(:ticks) do
      [
        { instrument_token: 123456, last_price: 2500.50, mode: 'quote' },
        { instrument_token: 234567, last_price: 3500.75, mode: 'quote' }
      ]
    end
    let(:default_time) { Time.zone.now }

    before do
      allow(TradeEqt).to receive(:redis_stream).and_return(Redis.new)
    end

    it 'publishes ticks to Redis stream' do
      redis_mock = instance_double(Redis)
      pipeline_mock = double('pipeline')

      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow(redis_mock).to receive(:pipelined).and_yield(pipeline_mock)

      expect(pipeline_mock).to receive(:xadd).with(
        'stream:ticks',
        hash_including(
          instrument_token: 123456,
          last_price: 2500.50,
          mode: 'quote'
        )
      )

      expect(pipeline_mock).to receive(:xadd).with(
        'stream:ticks',
        hash_including(
          instrument_token: 234567,
          last_price: 3500.75,
          mode: 'quote'
        )
      )

      described_class.publish_batch(ticks, default_time)
    end

    it 'includes timestamp in published data' do
      redis_mock = instance_double(Redis)
      pipeline_mock = double('pipeline')
      freeze_time = Time.zone.local(2024, 1, 15, 10, 30, 0)

      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)
      allow(redis_mock).to receive(:pipelined).and_yield(pipeline_mock)

      expect(pipeline_mock).to receive(:xadd).with(
        'stream:ticks',
        hash_including(ts: freeze_time.to_i)
      ).twice

      described_class.publish_batch(ticks, freeze_time)
    end

    it 'uses pipelining for batch efficiency' do
      redis_mock = instance_double(Redis)

      allow(TradeEqt).to receive(:redis_stream).and_return(redis_mock)

      expect(redis_mock).to receive(:pipelined).once

      described_class.publish_batch(ticks, default_time)
    end
  end
end
