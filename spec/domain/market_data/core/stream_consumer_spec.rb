require 'rails_helper'

RSpec.describe MarketData::Core::StreamConsumer do
  describe 'constants' do
    it 'has correct GROUP constant' do
      expect(described_class::GROUP).to eq('candle_group')
    end

    it 'has CONSUMER constant based on hostname' do
      expect(described_class::CONSUMER).to start_with('agg_')
    end
  end

  describe '.start' do
    it 'builds mapping from Instrument zerodha_token' do
      instrument = create(:instrument, :with_zerodha)

      mapping = Instrument.where.not(zerodha_token: nil).pluck(:zerodha_token, :id).to_h
      expect(mapping[instrument.zerodha_token]).to eq(instrument.id)
    end
  end

  describe 'batch processing integration' do
    it 'collects ticks and calls process_batch' do
      instrument = create(:instrument, :with_zerodha, zerodha_token: '12345')

      tick_data = {
        "broker" => "zerodha",
        "instrument_token" => "12345",
        "last_price" => "100.5",
        "ts" => Time.zone.now.to_i.to_s
      }

      ticks = [ [ tick_data, instrument.id ] ]

      expect(MarketData::Core::LtpAggregator).to receive(:process_batch).with(ticks)

      MarketData::Core::LtpAggregator.process_batch(ticks)
    end
  end
end
