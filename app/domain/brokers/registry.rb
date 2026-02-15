class Brokers::Registry
  class UnknownBrokerError < StandardError; end

  REGISTRY = {
    zerodha: {
      historical_candle_import: Instruments::HistoricalCandles::ZerodhaImportService,
      api_service: Zerodha::ApiService
    }
  }.freeze

  def self.fetch(broker, type:)
    broker = broker.to_sym

    config = REGISTRY[broker]
    raise UnknownBrokerError, "Unknown broker: #{broker}" unless config

    klass = config[type]
    raise UnknownBrokerError, "Unknown adapter type: #{type}" unless klass

    klass
  end

  def self.broker_config_for(broker)
    Rails.application.credentials.dig(:brokers, broker)
  end
end
