require 'rails_helper'

RSpec.describe MarketData::Brokers::Zerodha::Websocket::ConnectionManager do
  let(:user) { create(:user) }
  let!(:api_config) do
    create(:api_configuration,
      user: user,
      api_name: 'zerodha',
      api_key: 'test_api_key',
      access_token: 'test_access_token',
      oauth_authorized_at: Time.current,
      token_expires_at: 1.day.from_now
    )
  end

  describe '.call' do
    it 'creates new instance with batch and calls it' do
      manager = instance_double(described_class)
      allow(described_class).to receive(:new).with(batch: 1).and_return(manager)
      allow(manager).to receive(:call)

      described_class.call(batch: 1)

      expect(manager).to have_received(:call)
    end
  end

  describe '#initialize' do
    it 'accepts valid batch numbers' do
      expect { described_class.new(batch: 1) }.not_to raise_error
      expect { described_class.new(batch: 2) }.not_to raise_error
    end

    it 'raises error for invalid batch numbers' do
      expect { described_class.new(batch: 0) }.to raise_error(ArgumentError, /Invalid batch number/)
      expect { described_class.new(batch: 3) }.to raise_error(ArgumentError, /Invalid batch number/)
    end

    it 'converts string batch to integer' do
      expect { described_class.new(batch: '1') }.not_to raise_error
    end
  end

  describe '#call' do
    let(:instrument1) { create(:instrument, :tradeable) }
    let(:instrument2) { create(:instrument, :tradeable) }

    before do
      create(:instruments_broker, instrument: instrument1, broker: 'zerodha', exchange: 'nse', token: '100')
      create(:instruments_broker, instrument: instrument2, broker: 'zerodha', exchange: 'nse', token: '200')
    end

    it 'splits tokens between batches' do
      manager = described_class.new(batch: 1)

      tokens = Instruments::Broker.zerodha
                 .joins(:instrument)
                 .merge(Instrument.tradeable)
                 .order(:exchange)
                 .group_by(&:instrument_id)
                 .map { |i, rows| rows[0].token.to_i }
      tokens = tokens.sort
      mid = tokens.length / 2

      expected_batch1_tokens = tokens[0...mid]

      allow(manager).to receive(:establish)

      manager.call

      expect(manager).to have_received(:establish).with(expected_batch1_tokens)
    end
  end

  describe 'Redis keys' do
    it 'generates correct status key for batch 1' do
      manager = described_class.new(batch: 1)
      expect(manager.send(:redis_ws_status_key)).to eq('zerodha:ws1:running')
    end

    it 'generates correct status key for batch 2' do
      manager = described_class.new(batch: 2)
      expect(manager.send(:redis_ws_status_key)).to eq('zerodha:ws2:running')
    end

    it 'generates correct heartbeat key' do
      manager = described_class.new(batch: 1)
      expect(manager.send(:redis_ws_heartbeat_key)).to eq('zerodha:ws1:heartbeat')
    end

    it 'generates correct command key' do
      manager = described_class.new(batch: 1)
      expect(manager.send(:redis_ws_command_key)).to eq('zerodha:ws1:command')
    end
  end
end
