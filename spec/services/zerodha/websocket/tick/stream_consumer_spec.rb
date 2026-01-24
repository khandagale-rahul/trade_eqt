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

  # Note: The .start method runs an infinite loop, making it difficult to test directly.
  # In a production setting, you would typically test this with integration tests
  # or by extracting the loop body into a separate testable method.
end
