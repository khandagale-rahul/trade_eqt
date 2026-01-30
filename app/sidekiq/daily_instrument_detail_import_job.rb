class DailyInstrumentDetailImportJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 10.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    sync_instruments_from_nse
    sync_instruments_from_bse
    sync_instruments_from_zerodha
    sync_mis_eligibility_from_upstox
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end

  private

  def sync_instruments_from_nse
    nse_instrument_service = Instruments::Imports::Exchange::NseService.new
    Instruments::ImportService.new(nse_instrument_service).call
  end

  def sync_instruments_from_bse
    bse_instrument_service = Instruments::Imports::Exchange::BseService.new
    Instruments::ImportService.new(bse_instrument_service).call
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
    return if zerodha_api_service.nil?

    zerodha_instrument_service = Instruments::Imports::Broker::ZerodhaService.new(
      api_service: zerodha_api_service
    )
    Instruments::ImportService.new(zerodha_instrument_service).call
  end

  def sync_mis_eligibility_from_upstox
    upstox_mis_service = Instruments::Imports::DataProvider::UpstoxMisService.new(exchange: :nse)
    Instruments::ImportService.new(upstox_mis_service).call
  rescue RestClient::ExceptionWithResponse, Zlib::GzipFile::Error, JSON::ParserError => e
    Sentry.capture_exception(e, extra: { service: "UpstoxMisService" })
    Rails.logger.error("Failed to sync MIS eligibility from Upstox: #{e.message}")
  end
end
