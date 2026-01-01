class DailyInstrumentDetailImportJob
  include Sidekiq::Job

  def perform(*args)
    sync_instruments_from_nse
    sync_instruments_from_bse

    sync_instruments_from_zerodha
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
    @zerodha_api_config ||= ApiConfiguration.active.find_by(api_name: "zerodha")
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
end
