class MarketData::Brokers::Zerodha::Tick::Parser
  def self.call(binary_data)
    return [] if binary_data.nil? || binary_data.empty?

    ticks = []
    offset = 0

    # First 2 bytes contain the number of packets
    num_packets = binary_data[0, 2].unpack1("n")
    return [] unless num_packets

    offset += 2

    num_packets.times do
      # Next 2 bytes contain the packet length
      break if offset + 2 > binary_data.bytesize

      packet_length = binary_data[offset, 2].unpack1("n")
      break if packet_length.nil?

      offset += 2

      # Extract packet data
      break if offset + packet_length > binary_data.bytesize

      packet_data = binary_data[offset, packet_length]
      offset += packet_length

      # Parse the packet based on its length
      tick = parse_packet(packet_data, packet_length)
      ticks << tick if tick
    end

    ticks
  end

  def self.parse_packet(packet_data, packet_length)
    return nil if packet_data.nil? || packet_data.empty?

    # First 4 bytes are always the instrument token
    instrument_token = packet_data[0, 4].unpack1("N")

    tick = { instrument_token: instrument_token }

    case packet_length
    when 8
      # LTP mode (only instrument token and LTP)
      parse_ltp_mode(packet_data, tick)
    when 28, 32
      # Quote mode for indices
      parse_quote_mode_indices(packet_data, tick)
    when 44
      # Quote mode for equity
      parse_quote_mode(packet_data, tick)
    when 184
      # Full mode
      parse_full_mode(packet_data, tick)
    else
      Rails.logger.warn "Unknown packet length: #{packet_length}"
      tick
    end
  end

  # 8 bytes
  def self.parse_ltp_mode(data, tick)
    # Offset: 0-3 = instrument_token (already parsed)
    # Offset: 4-7 = last_price
    tick[:last_price] = data[4, 4].unpack1("N") / 100.0
    tick[:mode] = "ltp"
    tick
  end

  # 28, 32 bytes
  def self.parse_quote_mode(data, tick)
    offset = 4 # Skip instrument token

    tick[:mode] = "quote"
    # Last price
    tick[:last_price] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Last traded quantity
    tick[:last_quantity] = data[offset, 4].unpack1("N")
    offset += 4

    # Average trade price
    tick[:average_price] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Volume
    tick[:volume] = data[offset, 4].unpack1("N")
    offset += 4

    # Buy quantity
    tick[:buy_quantity] = data[offset, 4].unpack1("N")
    offset += 4

    # Sell quantity
    tick[:sell_quantity] = data[offset, 4].unpack1("N")
    offset += 4

    # open price
    tick[:day_open] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # high price
    tick[:day_high] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # low price
    tick[:day_low] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # close price
    tick[:day_close] = data[offset, 4].unpack1("N") / 100.0

    tick
  end

  # 44 bytes
  def self.parse_quote_mode_indices(data, tick)
    offset = 4

    tick[:mode] = "quote"

    # Last price
    tick[:last_price] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # High price
    tick[:ohlc] ||= {}
    tick[:ohlc][:high] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Low price
    tick[:ohlc][:low] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Open price
    tick[:ohlc][:open] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Close price
    tick[:ohlc][:close] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Change
    tick[:change] = data[offset, 4].unpack1("N") / 100.0
    offset += 4

    # Timestamp
    tick[:timestamp] = Time.at(data[offset, 4].unpack1("N"))

    tick
  end

  # 184 bytes
  def self.parse_full_mode(data, tick)
    # first 44 bytes structure is same as quote mode
    self.parse_quote_mode(data, tick)

    tick[:mode] = "full"

    offset = 44

    # Last traded timestamp
    tick[:last_traded_timestamp] = data[offset, 4].unpack1("N")
    offset += 4

    # OI (Open Interest)
    tick[:oi] = data[offset, 4].unpack1("N")
    offset += 4

    # OI day high
    tick[:oi_day_high] = data[offset, 4].unpack1("N")
    offset += 4

    # OI day low
    tick[:oi_day_low] = data[offset, 4].unpack1("N")
    offset += 4

    # Timestamp
    tick[:timestamp] = Time.at(data[offset, 4].unpack1("N"))
    offset += 4

    # Market depth (5 levels of bid and ask)
    tick[:depth] = {
      buy: [],
      sell: []
    }

    # Parse buy depth (5 levels)
    5.times do
      quantity = data[offset, 4].unpack1("N")
      price = data[offset + 4, 4].unpack1("N") / 100.0
      orders = data[offset + 8, 2].unpack1("n")
      offset += 12  # Each depth entry is 12 bytes

      tick[:depth][:buy] << {
        quantity: quantity,
        price: price,
        orders: orders
      }
    end

    # Parse sell depth (5 levels)
    5.times do
      quantity = data[offset, 4].unpack1("N")
      price = data[offset + 4, 4].unpack1("N") / 100.0
      orders = data[offset + 8, 2].unpack1("n")
      offset += 12

      tick[:depth][:sell] << {
        quantity: quantity,
        price: price,
        orders: orders
      }
    end

    tick
  end
end
