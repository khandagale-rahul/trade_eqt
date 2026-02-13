Rails.application.config.after_initialize do
  begin
    TradeEqt.redis_stream.xgroup(
      :create,
      "stream:ticks",
      "candle_group",
      "0",
      mkstream: true
    )
  rescue Redis::CommandError => e
    raise unless e.message.include?("BUSYGROUP")
  end
end
