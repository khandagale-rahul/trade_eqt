class TrimTickStreamJob
  include Sidekiq::Job

  def perform(*args)
    TradeEqt.redis.xtrim(
      "stream:ticks",
      1_000_000,
      approximate: true
    )
  end
end
