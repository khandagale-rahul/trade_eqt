module Orders
  class SyncTradesService
    class SyncError < StandardError; end

    def self.call(order:)
      new(order).call
    end

    def initialize(order)
      @order = order
      @api_config = order.api_configuration
    end

    def call
      return { status: "skipped", reason: "no_fills" } if @order.filled_quantity.zero?
      return { status: "skipped", reason: "no_broker_order_id" } if @order.broker_order_id.blank?

      adapter = resolve_adapter
      result = adapter.fetch_trades(@order)

      unless result[:success]
        return { status: "failed", message: result[:message] }
      end

      trades_data = result[:trades] || []
      return { status: "skipped", reason: "no_trades_data" } if trades_data.empty?

      created_trades = sync_trades(trades_data)

      if created_trades.any?
        Orders::OrderLogger.log(
          order:      @order,
          event_type: "trades_synced",
          source:     "Orders::SyncTradesService",
          message:    "#{created_trades.size} trade(s) synced from broker",
          data:       {
            trades_synced:    created_trades.size,
            total_quantity:   created_trades.sum(&:quantity),
            average_price:    @order.average_price
          }
        )
      end

      { status: "success", trades_synced: created_trades.size, trades: created_trades }
    end

    private

    def resolve_adapter
      case @api_config.api_name
      when "zerodha"
        Adapters::ZerodhaAdapter.new(@api_config)
      else
        raise SyncError, "Unsupported broker: #{@api_config.api_name}"
      end
    end

    def sync_trades(trades_data)
      created_trades = []

      trades_data.each do |trade_data|
        trade = find_or_create_trade(trade_data)
        created_trades << trade if trade.persisted?
      end

      created_trades
    end

    def find_or_create_trade(trade_data)
      reference_number = trade_data[:reference_number]

      existing_trade = @order.trades.find_by(reference_number: reference_number)
      return existing_trade if existing_trade

      @order.trades.create!(
        reference_number: reference_number,
        exchange_reference_number: trade_data[:exchange_reference_number],
        quantity: trade_data[:quantity],
        price: trade_data[:price],
        transaction_type: normalize_transaction_type(trade_data[:transaction_type]),
        traded_at: parse_timestamp(trade_data[:traded_at]),
        broker_data: trade_data[:broker_data]
      )
    end

    def parse_timestamp(timestamp)
      return Time.current if timestamp.blank?

      Time.parse(timestamp.to_s)
    rescue ArgumentError
      Time.current
    end

    def normalize_transaction_type(value)
      value.to_s.downcase
    end
  end
end
