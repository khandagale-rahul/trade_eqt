class DailyInstrumentDetailImportJob
  include Sidekiq::Job

  def perform(*args)
    nse_instrument_service = Instruments::Imports::Exchange::NseService.new
    Instruments::ImportService.new(nse_instrument_service).call

    bse_instrument_service = Instruments::Imports::Exchange::BseService.new
    Instruments::ImportService.new(bse_instrument_service).call

    zerodha_api_config = ApiConfiguration.active.find_by(api_name: "zerodha")
    zerodha_instrument_service = Instruments::Imports::Broker::ZerodhaService.new(
      api_key: zerodha_api_config.api_key,
      access_token: zerodha_api_config.access_token
    ) if zerodha_api_config.present?
    Instruments::ImportService.new(zerodha_instrument_service).call if zerodha_instrument_service.present?
  end
end
