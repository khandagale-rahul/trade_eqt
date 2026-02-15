require "websocket-client-simple"
require "json"

class MarketData::Brokers::Zerodha::Websocket::EstablishConnection
  attr_reader :ws, :subscribed_instruments

  def initialize(api_key, access_token)
    @api_key = api_key
    @access_token = access_token
    @subscribed_instruments = []
    @ws = nil
    @on_connect_callback = nil
    @on_message_callback = nil
    @on_error_callback = nil
    @on_disconnect_callback = nil
  end

  def on_connect(&block)
    @on_connect_callback = block
  end

  def on_message(&block)
    @on_message_callback = block
  end

  def on_error(&block)
    @on_error_callback = block
  end

  def on_disconnect(&block)
    @on_disconnect_callback = block
  end

  def connect
    url = "wss://ws.kite.trade?api_key=#{@api_key}&access_token=#{@access_token}"

    @ws = WebSocket::Client::Simple.connect(url)

    service = self

    @ws.on :open do
      callback = service.instance_variable_get(:@on_connect_callback)
      callback&.call
    end

    @ws.on :message do |msg|
      callback = service.instance_variable_get(:@on_message_callback)
      callback&.call(msg.data)
    end

    @ws.on :error do |e|
      callback = service.instance_variable_get(:@on_error_callback)
      callback.call(e)
    end

    @ws.on :close do |event|
      callback = service.instance_variable_get(:@on_disconnect_callback)
      callback&.call(event)
    end
  end

  # instruments should be an array of instrument tokens
  # mode can be 'ltp', 'quote', or 'full'
  def subscribe(instruments, mode = "ltp")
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

  def change_mode(instruments, mode)
    message = {
      a: "mode",
      v: [ mode, instruments ]
    }

    @ws.send(message.to_json)
  end

  def close
    @ws.close if @ws
  end
end
