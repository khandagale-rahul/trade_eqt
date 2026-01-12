class TradingSession
  def self.active?(time = Time.zone.now)
    start_time = time.change(hour: 9,  min: 15)
    end_time = time.change(hour: 15,  min: 30)

    time.between?(start_time, end_time)
  end
end
