module Orders
  module Simulation
    class FillService
      def self.call(orders:, api_config:)
        new(orders, api_config).call
      end

      def initialize(orders, api_config)
        @orders = orders
        @api_config = api_config
      end

      def call
        return if @orders.empty?

        instrument_ids = @orders.map(&:instrument_id)
        ltp_map = fetch_ltps_from_redis(instrument_ids)

        missing_ids = ltp_map.filter_map { |id, ltp| id if ltp.nil? }
        ltp_map.merge!(fetch_ltps_via_api(missing_ids)) if missing_ids.any?

        Order.transaction do
          @orders.each do |order|
            order.update!(
              status: "completed",
              average_price: ltp_map[order.instrument_id],
              filled_quantity: order.quantity,
              status_changed_at: Time.current
            )
          end
        end
      end

      private

      def fetch_ltps_from_redis(instrument_ids)
        redis_ltps = TradeEqt.redis.mget(*instrument_ids.map { |id| "ltp:#{id}" })
        instrument_ids.zip(redis_ltps).each_with_object({}) do |(id, val), map|
          map[id] = val&.to_f
        end
      end

      def fetch_ltps_via_api(instrument_ids)
        return {} if @api_config.nil? || @api_config.requires_reauthorization?

        instruments = Instrument.where(id: instrument_ids).includes(:instruments_exchanges)
        key_to_id = instruments.each_with_object({}) do |instrument, map|
          exchange_record = instrument.instruments_exchanges.detect(&:nse?) || instrument.instruments_exchanges.first
          exchange = exchange_record&.exchange&.upcase || "NSE"
          map["#{exchange}:#{instrument.symbol}"] = instrument.id
        end

        return {} if key_to_id.empty?

        api_service_class = Brokers::Registry.fetch(@api_config.api_name, type: :api_service)
        api = api_service_class.new(api_key: @api_config.api_key, access_token: @api_config.access_token)
        api.quote_ltp(i: key_to_id.keys.join("&i="))
        return {} unless api.response[:status] == "success"

        key_to_id.each_with_object({}) do |(key, id), result|
          ltp = api.response.dig(:data, key, :last_price)&.to_f
          result[id] = ltp if ltp
        end
      rescue => e
        Rails.logger.error("[Orders::Simulation::FillService] LTP API fallback failed: #{e.message}")
        {}
      end
    end
  end
end
