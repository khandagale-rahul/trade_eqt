class TrimTickStreamJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  on_conflict: { client: :log, server: :reject }

  def perform
    TradeEqt.redis.xtrim(
      "stream:ticks",
      1_000_000,
      approximate: true
    )
  end
end
