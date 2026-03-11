module Orders
  module StopLoss
    module Hwm
      KEY = ->(order_id) { "trailing_sl:hwm:#{order_id}" }
      TTL = 8.hours.to_i
    end
  end
end
