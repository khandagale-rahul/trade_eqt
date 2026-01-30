class TrimTickStreamJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 10.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    TradeEqt.redis.xtrim(
      "stream:ticks",
      1_000_000,
      approximate: true
    )
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end
end
