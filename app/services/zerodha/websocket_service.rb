require "websocket-client-simple"
require "json"

class Zerodha::WebsocketService
  attr_reader :ws, :subscribed_instruments

  def initialize(api_key, access_token)
    @api_key = api_key
    @access_token = access_token
    @subscribed_instruments = []
    @ws = nil
  end

  def connect
    url = "wss://ws.kite.trade?api_key=#{@api_key}&access_token=#{@access_token}"

    @ws = WebSocket::Client::Simple.connect(url)

    client = self

    @ws.on :open do
      Rails.logger.info "WebSocket connection established with Zerodha"
      client.send(:on_connect)
    end

    @ws.on :message do |msg|
      client.send(:handle_message, msg.data)
    end

    @ws.on :error do |e|
      Rails.logger.error "WebSocket error: #{e.message}"
      client.send(:on_error, e)
    end

    @ws.on :close do |e|
      Rails.logger.info "WebSocket connection closed: #{e}"
      client.send(:on_close, e)
    end
  end

  def subscribe(instruments, mode = "ltp")
    # instruments should be an array of instrument tokens
    # mode can be 'ltp', 'quote', or 'full'
    message = {
      a: "mode",
      v: [ mode, instruments ]
    }

    @ws.send(message.to_json)
    @subscribed_instruments.concat(instruments)
    Rails.logger.info "Subscribed to instruments: #{instruments}"
  end

  def unsubscribe(instruments)
    message = {
      a: "unsubscribe",
      v: instruments
    }

    @ws.send(message.to_json)
    @subscribed_instruments -= instruments
    Rails.logger.info "Unsubscribed from instruments: #{instruments}"
  end

  def set_mode(mode, instruments)
    # Change mode for specific instruments
    message = {
      a: mode,
      v: instruments
    }

    @ws.send(message.to_json)
  end

  def close
    @ws.close if @ws
  end

  private

  def on_connect
    # Override this method or use callbacks
    Rails.logger.info "Connected successfully"
  end

  def handle_message(data)
    # Zerodha sends binary data, you'll need to parse it
    # For text messages (like acknowledgments):
    begin
      parsed_data = JSON.parse(data)
      process_tick_data(parsed_data)
    rescue JSON::ParserError
      # Handle binary tick data
      process_binary_tick(data)
    end
  end

  def process_tick_data(data)
    # Process the tick data
  end

  def process_binary_tick(binary_data)
    # Zerodha sends binary data that needs to be unpacked
    # You'll need to implement binary parsing based on Zerodha's protocol
    begin
      ticks = Zerodha::TickParser.parse(binary_data)

      Rails.logger.debug "Ticks: #{ticks}"
    rescue => e
      Rails.logger.error "Error parsing binary tick: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
    end
  end

  def on_error(error)
    # Handle errors - maybe reconnect logic
    Rails.logger.error "WebSocket error occurred: #{error}"
  end

  def on_close(event)
    # Handle connection close - implement reconnection logic
    Rails.logger.info "WebSocket closed"
  end
end
