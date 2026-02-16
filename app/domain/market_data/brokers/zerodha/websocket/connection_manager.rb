class MarketData::Brokers::Zerodha::Websocket::ConnectionManager
  VALID_BATCHES = [ 1, 2 ].freeze

  def self.call(**options)
    new(batch: options[:batch]).call
  end

  def initialize(batch:)
    @batch = batch.to_i
    validate_batch!
  end

  def call
    # For each instrument_id, it picks the row with the lowest exchange value
    tokens = Instruments::Broker.zerodha
               .joins(:instrument)
               .merge(Instrument.available_for_trading)
               .select("DISTINCT ON (instrument_id) token")
               .order(:instrument_id, :exchange)
               .pluck(:token)
               .map(&:to_i)
               .sort
    mid = tokens.length / 2

    Rails.logger.info @batch

    tokens_batch = @batch == 1 ? tokens[0...mid] : tokens[mid..-1]
    establish(tokens_batch)
  end

  private

  def validate_batch!
    unless VALID_BATCHES.include?(@batch)
      raise ArgumentError, "Invalid batch number: #{@batch}. Must be one of #{VALID_BATCHES.join(', ')}"
    end
  end

  def redis_ws_status_key
    "zerodha:ws#{@batch}:running"
  end

  def redis_ws_heartbeat_key
    "zerodha:ws#{@batch}:heartbeat"
  end

  def redis_ws_command_key
    "zerodha:ws#{@batch}:command"
  end

  def establish(tokens)
    @redis_connection = TradeEqt.redis_ws

    api_config = ApiConfiguration.for_admin.active.zerodha.last
    return unless api_config

    client = MarketData::Brokers::Zerodha::Websocket::EstablishConnection.new(api_config.api_key, api_config.access_token)

    client.on_connect do
      Rails.logger.info "WebSocket connection established with Zerodha"
      @redis_connection.set(redis_ws_status_key, "1")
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
    client.subscribe(tokens, "quote")

    keep_running
  rescue => e
    Rails.logger.error "Exception occurred in [WS] => #{e.message}"
  ensure
    Rails.logger.error "Closing WebSocket connection"
    client&.close
    @redis_connection.set(redis_ws_status_key, "0")
  end

  private

  def handle_message(data)
    begin
      parsed_data = JSON.parse(data)
      process_tick_data(parsed_data)
    rescue JSON::ParserError
      process_binary_tick(data)
    end

    @redis_connection.set(redis_ws_heartbeat_key, Time.zone.now.to_i)
  end

  def process_tick_data(data)
    # Process the tick data
  end

  def process_binary_tick(binary_data)
    MarketData::Brokers::Zerodha::Tick::Manager.call(binary_data, Time.zone.now)
  end

  def keep_running
    loop do
      if @redis_connection.get(redis_ws_command_key) == "stop"
        break
      end

      sleep 3
    end
  end
end
