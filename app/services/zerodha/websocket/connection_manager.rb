class Zerodha::Websocket::ConnectionManager
  def self.call
    new.call
  end

  def call
    @redis_connection = Redis.new(
                         url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                       )

    api_config = ApiConfiguration.active.zerodha.last
    return unless api_config

    client = Zerodha::Websocket::EstablishConnection.new(api_config.api_key, api_config.access_token)

    client.on_connect do
      Rails.logger.info "WebSocket connection established with Zerodha"
      @redis_connection.set("zerodha:ws:running", "1")
    end

    client.on_message do |data|
      handle_message(data)
    end

    client.on_error do |error|
      Rails.logger.error "WebSocket error occurred: #{error}"
    end

    client.on_disconnect do |event|
      Rails.logger.info "WebSocket disconnected: #{event}"
    end

    client.connect
    sleep 2
    tokens = Instruments::Broker.zerodha.order(:exchange).group_by(&:instrument_id).map { |i, rows| rows[0].token.to_i }
    client.subscribe(tokens, "ltp")

    keep_running
  ensure
    client&.close
    @redis_connection.set("zerodha:ws:running", "0")
  end

  private

  def handle_message(data)
    begin
      parsed_data = JSON.parse(data)
      process_tick_data(parsed_data)
    rescue JSON::ParserError
      process_binary_tick(data)
    end

    @redis_connection.set("zerodha:ws:heartbeat", Time.now.to_i)
  end

  def process_tick_data(data)
    # Process the tick data
  end

  def process_binary_tick(binary_data)
    begin
      ticks = Zerodha::Websocket::TickProcessor.parse(binary_data)

      Rails.logger.info "Ticks: #{ticks}"
    rescue => e
      Rails.logger.error "Error parsing binary tick: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
    end
  end

  def keep_running
    loop do
      if @redis_connection.get("zerodha:ws:command") == "stop"
        @redis_connection.del("zerodha:ws:command")
        break
      end

      sleep 3
    end
  end
end
