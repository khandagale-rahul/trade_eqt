class TrimTickStreamJob
  include Sidekiq::Job
  sidekiq_options backtrace: true

  def perform
    TradeEqt.redis.xtrim(
      "stream:ticks",
      1_000_000,
      approximate: true
    )
  end
end
