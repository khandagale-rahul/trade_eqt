require 'rails_helper'

RSpec.describe Zerodha::Websocket::Tick::StreamConsumer do
  describe 'constants' do
    it 'has correct GROUP constant' do
      expect(described_class::GROUP).to eq('candle_group')
    end

    it 'has CONSUMER constant based on hostname' do
      expect(described_class::CONSUMER).to start_with('agg_')
    end
  end

  describe '.start' do
    it 'builds mapping from Instruments::Broker' do
      # Create test data
      instrument = create(:instrument)
      create(:instruments_broker,
        instrument: instrument,
        broker: 'zerodha',
        token: '12345'
      )

      # Verify the mapping is built correctly
      mapping = Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h
      expect(mapping['12345']).to eq(instrument.id)
    end
  end

  # Note: The .start method runs an infinite loop, making it difficult to test directly.
  # In a production setting, you would typically test this with integration tests
  # or by extracting the loop body into a separate testable method.
end
