class Zerodha::SyncHistoricalCandleJob
  include Sidekiq::Job

  queue_as :candle_sync
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 30.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  API_RATE_LIMIT = 3

  def perform(options = {})
    from_timestamp = options["from_timestamp"].presence ? Time.parse(options["from_timestamp"].to_s) : Time.now.change(hour: 9, min: 15)
    to_timestamp = options["to_timestamp"].presence ? Time.parse(options["to_timestamp"].to_s) : Time.now

    return Rails.logger.error("Error: Date Range should be less than or equal to 30 days") if ((to_timestamp-from_timestamp)/1.day).round > 30
    return Rails.logger.error("Error: Invalid Date Range") if to_timestamp < from_timestamp

    set_zerodha_api_service
    if @zerodha_api_service.nil?
      Rails.logger.error("Zerodha API Configuration is missing")
      return
    end

    from_timestamp = from_timestamp.strftime("%Y-%m-%d %H:%M:%S")
    to_timestamp = to_timestamp.strftime("%Y-%m-%d %H:%M:%S")

    Instrument.available_for_trading.find_each(batch_size: 100) do |instrument|
      [
        # "minute",
        # "3minute",
        "5minute",
        # "10minute",
        "15minute",
        # "30minute"
        # "60minute",
        "day"
      ].each_slice(API_RATE_LIMIT) do |interval_batch|
        execute_with_min_interval(1.0) do
          interval_batch.each do |interval|
            zerodha_import_service = Instruments::HistoricalCandles::ZerodhaImportService.new(
              api_service: @zerodha_api_service,
              from_timestamp: from_timestamp,
              to_timestamp: to_timestamp,
              instrument: instrument,
              interval: interval,
              with_oi: false
            )

            Instruments::ImportService.new(zerodha_import_service).call
          end
        end
      end
    end
  end

  # Define which arguments make the job unique
  def self.lock_args_method(options = {})
    [
      options["from_timestamp"],
      options["to_timestamp"]
    ]
  end

  private

  def set_zerodha_api_service
    zerodha_api_config = ApiConfiguration.for_admin.active.find_by(api_name: "zerodha")
    @zerodha_api_service = if zerodha_api_config
      Zerodha::ApiService.new(
        api_key: zerodha_api_config.api_key,
        access_token: zerodha_api_config.access_token
      )
    end
  end

  def execute_with_min_interval(interval)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    yield

    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    sleep([ interval - elapsed, 0 ].max)
  end
end
