module Orders
  class StatusMapper
    ZERODHA_STATUS_MAP = {
      "OPEN" => "open",
      "COMPLETE" => "completed",
      "CANCELLED" => "cancelled",
      "REJECTED" => "rejected",
      "TRIGGER PENDING" => "trigger_pending",
      "OPEN PENDING" => "placed",
      "VALIDATION PENDING" => "placed",
      "PUT ORDER REQ RECEIVED" => "placed",
      "MODIFY PENDING" => "open",
      "CANCEL PENDING" => "open",
      "AMO REQ RECEIVED" => "placed"
    }.freeze

    def self.call(broker:, status:)
      new(broker, status).map
    end

    def initialize(broker, status)
      @broker = broker
      @status = status&.upcase
    end

    def map
      case @broker.to_s
      when "zerodha"
        ZERODHA_STATUS_MAP[@status] || "pending"
      else
        "pending"
      end
    end
  end
end
