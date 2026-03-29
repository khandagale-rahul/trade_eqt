class Subscriptions::ExpireJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 5.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    log_job_start
    start_time = Time.current

    expired_count = Subscription
      .where(status: [ Subscription.statuses[:active], Subscription.statuses[:trialing] ])
      .where("expires_at < ?", Time.current)
      .update_all(status: Subscription.statuses[:expired], updated_at: Time.current)

    job_logger.info({ message: "Expired subscriptions", count: expired_count })
    log_job_end(start_time: start_time, expired_count: expired_count)
  rescue => e
    log_job_error(e)
    raise
  end

  def self.lock_args_method
    []
  end
end
