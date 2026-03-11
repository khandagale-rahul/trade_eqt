module Orders
  module Adapters
    class Base
      MAX_MODIFICATIONS = 28

      def initialize(api_configuration)
        @api_config = api_configuration
      end

      def place_order(order)
        raise NotImplementedError
      end

      def modify_order(order, params)
        raise NotImplementedError
      end

      def cancel_order(order)
        raise NotImplementedError
      end

      def fetch_trades(order)
        raise NotImplementedError
      end

      def find_order_by_tag(tag)
        raise NotImplementedError
      end

      def build_payload(order)
        raise NotImplementedError
      end

      protected

      def api_client
        raise NotImplementedError
      end
    end
  end
end
