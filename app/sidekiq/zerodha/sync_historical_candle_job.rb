class Zerodha::SyncHistoricalCandleJob
  include Sidekiq::Job

  def perform(from_timestamp: Time.now.change(hour: 9, min: 15), to_timestamp: Time.now)
    return "Error: Date Range should be less than or equal to 30 days" if ((to_timestamp-from_timestamp)/1.day).round > 30
    return "Error: Invalid Date Range" if to_timestamp < from_timestamp

    return if zerodha_api_service.nil?

    zerodha_import_service = Instruments::HistoricalCandles::ZerodhaImportService.new(
      api_service: zerodha_api_service,
      from_timestamp: from_timestamp.strftime("%Y-%m-%d %H:%M:%S"),
      to_timestamp: to_timestamp.strftime("%Y-%m-%d %H:%M:%S"),
      instrument: nil,
      interval: nil,
      with_oi: false
    )
    Instrument.find_each(batch_size: 100) do |instrument|
      [
        [
          # "minute",
          # "3minute",
          "5minute"
        ],
        [
          # "10minute",
          "15minute"
          # "30minute"
        ],
        [
          # "60minute",
          "day"
        ]
      ].each do |interval_batch|
        interval_batch.each do |interval|
          zerodha_import_service.instance_variable_set(:@instrument, instrument)
          zerodha_import_service.instance_variable_set(:@interval, interval)

          Instruments::ImportService.new(zerodha_import_service).call
        end
        sleep 0.5
      end
    end
  end

  private

  def zerodha_api_service
    @zerodha_api_config ||= ApiConfiguration.active.find_by(api_name: "zerodha")
    @zerodha_api_service ||= if @zerodha_api_config
      Zerodha::ApiService.new(
        api_key: @zerodha_api_config.api_key,
        access_token: @zerodha_api_config.access_token
      )
    end
  end
end
