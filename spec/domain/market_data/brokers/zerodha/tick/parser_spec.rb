require 'rails_helper'

RSpec.describe MarketData::Brokers::Zerodha::Tick::Parser do
  describe '.call' do
    context 'with nil or empty data' do
      it 'returns empty array for nil data' do
        expect(described_class.call(nil)).to eq([])
      end

      it 'returns empty array for empty string' do
        expect(described_class.call('')).to eq([])
      end
    end

    context 'with LTP mode packet (8 bytes)' do
      it 'parses instrument token and last price' do
        # Build packet: 1 packet, 8 bytes long
        # num_packets (2 bytes) + packet_length (2 bytes) + instrument_token (4 bytes) + last_price (4 bytes)
        num_packets = [ 1 ].pack('n')
        packet_length = [ 8 ].pack('n')
        instrument_token = [ 123456 ].pack('N')
        last_price = [ 250050 ].pack('N') # 2500.50 * 100

        binary_data = num_packets + packet_length + instrument_token + last_price

        ticks = described_class.call(binary_data)

        expect(ticks.length).to eq(1)
        expect(ticks[0][:instrument_token]).to eq(123456)
        expect(ticks[0][:last_price]).to eq(2500.50)
        expect(ticks[0][:mode]).to eq('ltp')
      end
    end

    context 'with quote mode packet (44 bytes)' do
      it 'parses full quote data' do
        num_packets = [ 1 ].pack('n')
        packet_length = [ 44 ].pack('n')
        instrument_token = [ 123456 ].pack('N')
        last_price = [ 250050 ].pack('N')       # 2500.50
        last_quantity = [ 100 ].pack('N')
        average_price = [ 249000 ].pack('N')    # 2490.00
        volume = [ 1000000 ].pack('N')
        buy_quantity = [ 50000 ].pack('N')
        sell_quantity = [ 45000 ].pack('N')
        day_open = [ 248000 ].pack('N')         # 2480.00
        day_high = [ 252000 ].pack('N')         # 2520.00
        day_low = [ 246000 ].pack('N')          # 2460.00
        day_close = [ 247500 ].pack('N')        # 2475.00

        binary_data = num_packets + packet_length + instrument_token + last_price +
                      last_quantity + average_price + volume + buy_quantity +
                      sell_quantity + day_open + day_high + day_low + day_close

        ticks = described_class.call(binary_data)

        expect(ticks.length).to eq(1)
        expect(ticks[0][:instrument_token]).to eq(123456)
        expect(ticks[0][:last_price]).to eq(2500.50)
        expect(ticks[0][:last_quantity]).to eq(100)
        expect(ticks[0][:average_price]).to eq(2490.00)
        expect(ticks[0][:volume]).to eq(1000000)
        expect(ticks[0][:buy_quantity]).to eq(50000)
        expect(ticks[0][:sell_quantity]).to eq(45000)
        expect(ticks[0][:day_open]).to eq(2480.00)
        expect(ticks[0][:day_high]).to eq(2520.00)
        expect(ticks[0][:day_low]).to eq(2460.00)
        expect(ticks[0][:day_close]).to eq(2475.00)
        expect(ticks[0][:mode]).to eq('quote')
      end
    end

    context 'with multiple packets' do
      it 'parses all packets' do
        num_packets = [ 2 ].pack('n')

        # First packet (LTP)
        packet1_length = [ 8 ].pack('n')
        packet1_data = [ 123456 ].pack('N') + [ 250050 ].pack('N')

        # Second packet (LTP)
        packet2_length = [ 8 ].pack('n')
        packet2_data = [ 234567 ].pack('N') + [ 350075 ].pack('N')

        binary_data = num_packets + packet1_length + packet1_data + packet2_length + packet2_data

        ticks = described_class.call(binary_data)

        expect(ticks.length).to eq(2)
        expect(ticks[0][:instrument_token]).to eq(123456)
        expect(ticks[0][:last_price]).to eq(2500.50)
        expect(ticks[1][:instrument_token]).to eq(234567)
        expect(ticks[1][:last_price]).to eq(3500.75)
      end
    end

    context 'with unknown packet length' do
      it 'returns partial tick with instrument token only' do
        num_packets = [ 1 ].pack('n')
        packet_length = [ 12 ].pack('n') # Unknown length
        instrument_token = [ 123456 ].pack('N')
        unknown_data = [ 0, 0 ].pack('NN')

        binary_data = num_packets + packet_length + instrument_token + unknown_data

        ticks = described_class.call(binary_data)

        expect(ticks.length).to eq(1)
        expect(ticks[0][:instrument_token]).to eq(123456)
      end
    end
  end

  describe '.parse_packet' do
    context 'with nil or empty packet' do
      it 'returns nil for nil packet' do
        expect(described_class.parse_packet(nil, 8)).to be_nil
      end

      it 'returns nil for empty packet' do
        expect(described_class.parse_packet('', 8)).to be_nil
      end
    end
  end

  describe '.parse_ltp_mode' do
    it 'parses LTP data correctly' do
      data = [ 123456 ].pack('N') + [ 250050 ].pack('N')
      tick = { instrument_token: 123456 }

      result = described_class.parse_ltp_mode(data, tick)

      expect(result[:last_price]).to eq(2500.50)
      expect(result[:mode]).to eq('ltp')
    end
  end

  describe '.parse_quote_mode' do
    it 'parses quote data correctly' do
      data = [ 123456 ].pack('N') +  # instrument_token
             [ 250050 ].pack('N') +   # last_price
             [ 100 ].pack('N') +      # last_quantity
             [ 249000 ].pack('N') +   # average_price
             [ 1000000 ].pack('N') +  # volume
             [ 50000 ].pack('N') +    # buy_quantity
             [ 45000 ].pack('N') +    # sell_quantity
             [ 248000 ].pack('N') +   # day_open
             [ 252000 ].pack('N') +   # day_high
             [ 246000 ].pack('N') +   # day_low
             [ 247500 ].pack('N')     # day_close

      tick = { instrument_token: 123456 }

      result = described_class.parse_quote_mode(data, tick)

      expect(result[:mode]).to eq('quote')
      expect(result[:last_price]).to eq(2500.50)
      expect(result[:volume]).to eq(1000000)
    end
  end
end
