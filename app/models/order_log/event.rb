# frozen_string_literal: true

class OrderLog::Event
  include Mongoid::Document

  embedded_in :order_log

  field :event_type,  type: String
  validates :event_type, inclusion: { in: OrderLog::EVENT_TYPES }
  field :source,      type: String   # service or job class name
  field :message,     type: String   # human-readable one-liner
  field :status,      type: String   # order status at time of event
  field :data,        type: Hash,    default: {}
  field :error,       type: Hash,    default: {}
  field :occurred_at, type: Time
end
