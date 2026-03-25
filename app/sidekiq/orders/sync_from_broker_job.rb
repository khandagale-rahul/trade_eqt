class Orders::SyncFromBrokerJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  on_conflict: { client: :log, server: :reject }

  # All instances of this job are the same (no arguments) — only one run at a time
  def self.lock_args_method(*) = []

  def perform
    log_job_start
    start_time = Time.zone.now

    orders = Order.active.today.where.not(broker_order_id: nil).includes(:api_configuration, :user, :instrument)

    synced = 0
    skipped = 0
    failed = 0

    orders.each do |order|
      result = ::Orders::SyncFromBrokerService.call(order: order)
      case result[:status]
      when "success" then synced += 1
      when "skipped" then skipped += 1
      when "failed"  then failed += 1
      end
    rescue => e
      failed += 1
      log_job_error(e, order_id: order.id)
    end

    log_job_end(start_time: start_time, total: orders.size, synced: synced, skipped: skipped, failed: failed)
  end
end
