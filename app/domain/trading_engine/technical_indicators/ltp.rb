module TradingEngine
  module TechnicalIndicators
    class Ltp < Base
      MARKET_OPEN_TIME = { hour: 9, min: 15 }.freeze
      MARKET_CLOSE_TIME = { hour: 15, min: 30 }.freeze

      def self.compute_dependency(_fn_name, _parameters, dependencies)
        key = [ "close", "day" ]
        dependencies[key] ||= 1
      end

      def self.editor_metadata
        { label: "ltp", snippet: "ltp()", documentation: "Last traded price" }
      end

      def value
        # Backtest mode: context provides the current bar's close as synthetic LTP
        return context[:ltp_override][instrument_id] if context[:ltp_override]&.key?(instrument_id)

        if active_trading_day?
          fetch_ltp_from_redis
        else
          last_close_price
        end
      end

      private

        def active_trading_day?
          current_date = Time.zone.now

          cache = TradeEqt.redis.get("is_active_trading_day:#{current_date.beginning_of_day.to_i}")
          return cache == "true" if cache.present?

          is_active = TradingDay.active?(time: current_date)
          TradeEqt.redis.setex("is_active_trading_day:#{current_date.beginning_of_day.to_i}", 5.minutes.to_i, is_active.to_s)

          is_active
        end

        def fetch_ltp_from_redis
          TradeEqt.redis.get("ltp:#{instrument_id}")&.to_f
        end

        def last_close_price
          return nil unless data.any?

          close_instance = TradingEngine::TechnicalIndicators::Close.new(instrument_id: instrument_id, data: data, context: context)
          close_instance.value("day", 0)
        end
    end
  end
end
