# frozen_string_literal: true

class Orders::WriteLogJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options retry: 3, backtrace: false

  def perform(order_id, event_type, source, message, status, data, error, occurred_at)
    order = Order.includes(:instrument).find(order_id)
    now   = Time.current

    event_doc = {
      "_id"         => BSON::ObjectId.new,
      "event_type"  => event_type,
      "source"      => source,
      "message"     => message,
      "status"      => status,
      "data"        => data,
      "error"       => error,
      "occurred_at" => Time.parse(occurred_at)
    }

    # Atomic upsert: $setOnInsert only fires on document creation so metadata is
    # never overwritten. $push appends the event atomically — no load-modify-save
    # race that would lose concurrent events.
    OrderLog.collection.update_one(
      { order_id: order_id },
      {
        "$setOnInsert" => {
          "user_id"             => order.user_id,
          "strategy_id"         => order.strategy_id,
          "instrument_symbol"   => order.instrument.symbol,
          "instrument_exchange" => order.instrument.exchange,
          "order_role"          => resolve_order_role(order),
          "expires_at"          => now + OrderLog::RETENTION_DAYS.days,
          "created_at"          => now
        },
        "$push" => { "events" => event_doc },
        "$set"  => { "updated_at" => now }
      },
      upsert: true
    )
  rescue => e
    Rails.logger.error("[Orders::WriteLogJob] Failed to write log for order #{order_id}: #{e.message}")
    raise
  end

  private

  def resolve_order_role(order)
    if order.parent_order_id.nil?
      "entry"
    elsif order.stop_loss?
      "sl"
    else
      "exit"
    end
  end
end
