class MarketData::SyncHistoricalCandleJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :candle_sync
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 30.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  API_RATE_LIMIT = 3

  def perform(options = {})
    unless TradingDay.open?
      job_logger.warn "Market is closed today"
      return
    end

    log_job_start(options: options)
    start_time = Time.zone.now

    from_timestamp = options["from_timestamp"].presence ? Time.zone.parse(options["from_timestamp"].to_s) : Time.zone.now.change(hour: 9, min: 15)
    to_timestamp = options["to_timestamp"].presence ? Time.zone.parse(options["to_timestamp"].to_s) : Time.zone.now

    if ((to_timestamp - from_timestamp) / 1.day).round > 30
      job_logger.error({ message: "Date range exceeds 30 days", from: from_timestamp, to: to_timestamp })
      return
    end

    if to_timestamp < from_timestamp
      job_logger.error({ message: "Invalid date range", from: from_timestamp, to: to_timestamp })
      return
    end

    job_logger.info({ message: "Syncing historical candles", from: from_timestamp, to: to_timestamp })

    @broker = options[:broker].presence || :zerodha
    set_api_service
    if @api_service.nil?
      job_logger.error({ message: "API Configuration is missing for #{@broker}" })
      return
    end

    from_timestamp = from_timestamp.strftime("%Y-%m-%d %H:%M:%S")
    to_timestamp = to_timestamp.strftime("%Y-%m-%d %H:%M:%S")

    instruments_processed = 0
    intervals_synced = 0

    historical_candle_import_class = Brokers::Registry.fetch(@broker.to_sym, type: :historical_candle_import)

    instrument_tokens = preload_instrument_tokens

    Instrument.available_for_trading.find_each(batch_size: 100) do |instrument|
      next unless instrument_tokens[instrument.id]

      instruments_processed += 1

      if instruments_processed % 100 == 0
        job_logger.info({ message: "Progress update", instruments_processed: instruments_processed })
      end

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
            import_service = historical_candle_import_class.new(
              api_service: @api_service,
              from_timestamp: from_timestamp,
              to_timestamp: to_timestamp,
              instrument: instrument,
              instrument_token: instrument_tokens[instrument.id],
              interval: interval,
              with_oi: false
            )

            Instruments::ImportService.new(import_service).call
            intervals_synced += 1
          end
        end
      end
    end

    log_job_end(start_time: start_time, instruments_processed: instruments_processed, intervals_synced: intervals_synced)
  rescue => e
    log_job_error(e, options: options)
    raise
  end

  # Define which arguments make the job unique
  def self.lock_args_method(options = {})
    [
      options["from_timestamp"],
      options["to_timestamp"]
    ]
  end

  private

  def preload_instrument_tokens
    Instruments::Broker.zerodha
      .joins(:instrument)
      .merge(Instrument.available_for_trading)
      .select("DISTINCT ON (instrument_id) instrument_id, token")
      .order(:instrument_id, :exchange)
      .pluck(:instrument_id, :token)
      .to_h
  end

  def set_api_service
    api_config = ApiConfiguration.for_admin.active.send(@broker).first
    api_service_class = Brokers::Registry.fetch(@broker.to_sym, type: :api_service)

    @api_service = if api_config
      api_service_class.new(
        api_key: api_config.api_key,
        access_token: api_config.access_token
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
