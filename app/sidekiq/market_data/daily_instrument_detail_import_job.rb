class MarketData::DailyInstrumentDetailImportJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 10.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    unless TradingDay.open?
      job_logger.warn "Market is closed today"
      return
    end

    log_job_start
    start_time = Time.zone.now

    job_logger.info({ message: "Starting daily instrument detail import" })

    sync_instruments_from_nse
    # sync_instruments_from_bse  # BSE import disabled — NSE-only for now
    sync_instruments_from_zerodha
    # sync_mis_eligibility_from_upstox  # MIS eligibility now set by NseService based on series
    sync_nse_index_constituents

    log_job_end(start_time: start_time)
  rescue => e
    log_job_error(e)
    raise
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end

  private

  def sync_instruments_from_nse
    job_logger.info({ message: "Syncing instruments from NSE" })
    nse_instrument_service = Instruments::Imports::Exchange::NseService.new
    Instruments::ImportService.new(nse_instrument_service).call
    job_logger.info({ message: "NSE sync completed" })
  end

  def sync_instruments_from_bse
    job_logger.info({ message: "Syncing instruments from BSE" })
    bse_instrument_service = Instruments::Imports::Exchange::BseService.new
    Instruments::ImportService.new(bse_instrument_service).call
    job_logger.info({ message: "BSE sync completed" })
  end

  def zerodha_api_service
    @zerodha_api_config ||= ApiConfiguration.for_admin.active.find_by(api_name: "zerodha")
    @zerodha_api_service ||= if @zerodha_api_config
      Zerodha::ApiService.new(
        api_key: @zerodha_api_config.api_key,
        access_token: @zerodha_api_config.access_token
      )
    end
  end

  def sync_instruments_from_zerodha
    if zerodha_api_service.nil?
      job_logger.warn({ message: "Zerodha API service not configured, skipping" })
      return
    end

    job_logger.info({ message: "Syncing instruments from Zerodha" })
    zerodha_instrument_service = Instruments::Imports::Broker::ZerodhaService.new(
      api_service: zerodha_api_service
    )
    Instruments::ImportService.new(zerodha_instrument_service).call
    job_logger.info({ message: "Zerodha sync completed" })
  end

  def sync_nse_index_constituents
    job_logger.info({ message: "Syncing NSE index constituents" })
    Instruments::Imports::DataProvider::NseIndexImporterService.call
    job_logger.info({ message: "NSE index constituents sync completed" })
  end

  def sync_mis_eligibility_from_upstox
    job_logger.info({ message: "Syncing MIS eligibility from Upstox" })
    upstox_mis_service = Instruments::Imports::DataProvider::UpstoxMisService.new(exchange: :nse)
    Instruments::ImportService.new(upstox_mis_service).call
    job_logger.info({ message: "Upstox MIS sync completed" })
  rescue RestClient::ExceptionWithResponse, Zlib::GzipFile::Error, JSON::ParserError => e
    ExceptionNotifier.notify(e, extra: { service: "UpstoxMisService" })
    job_logger.error({ message: "Failed to sync MIS eligibility from Upstox", error: e.message })
  end
end
