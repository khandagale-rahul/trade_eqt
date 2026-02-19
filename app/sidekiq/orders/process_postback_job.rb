class Orders::ProcessPostbackJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true, retry: 3

  def perform(api_config_id, postback_data)
    log_job_start(api_config_id: api_config_id, order_id: postback_data["order_id"])
    start_time = Time.zone.now

    api_config = ApiConfiguration.find(api_config_id)

    job_logger.info({ message: "postback_data: #{postback_data}" })
    job_logger.info({ message: "Postback postback_data", **postback_data.symbolize_keys })

    order = ::Orders::PostbackHandler.call(
      api_config: api_config,
      params: postback_data.with_indifferent_access,
      logger: job_logger
    )

    if order
      log_job_end(start_time: start_time, order_id: order.id, status: order.status)
    else
      job_logger.warn({ message: "Order not found for postback", broker_order_id: postback_data["order_id"] })
    end
  rescue => e
    log_job_error(e, api_config_id: api_config_id)
    raise
  end
end
