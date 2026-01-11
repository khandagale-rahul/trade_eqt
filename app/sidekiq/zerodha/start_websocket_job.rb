class Zerodha::StartWebsocketJob
  include Sidekiq::Job

  def perform(*args)
    api_config = ApiConfiguration.active.zerodha.last
    return unless api_config

    client = Zerodha::WebsocketService.new(api_config.api_key, api_config.access_token)

    client.on_connect do
      Rails.logger.info "WebSocket connection established with Zerodha"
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
    tokens = Instruments::Broker.zerodha.order(:exchange).group_by(&:instrument_id).map { |i, rows| rows[0].token.to_i }
    client.subscribe(tokens, "ltp")

    sleep 5
    client.close
  end

  private

  def handle_message(data)
    begin
      parsed_data = JSON.parse(data)
      process_tick_data(parsed_data)
    rescue JSON::ParserError
      process_binary_tick(data)
    end
  end

  def process_tick_data(data)
    # Process the tick data
  end

  def process_binary_tick(binary_data)
    begin
      ticks = Zerodha::TickParser.parse(binary_data)

      Rails.logger.info "Ticks: #{ticks}"
    rescue => e
      Rails.logger.error "Error parsing binary tick: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
    end
  end
end
