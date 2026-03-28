class Orders::SyncChargesJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  on_conflict: { client: :log, server: :reject }

  # Singleton job — only one run at a time
  def self.lock_args_method(*) = []

  PRODUCT_MAP = Orders::Adapters::ZerodhaAdapter::PRODUCT_MAP
  ORDER_TYPE_MAP = Orders::Adapters::ZerodhaAdapter::ORDER_TYPE_MAP

  def perform
    log_job_start
    start_time = Time.zone.now

    orders = Order
      .completed
      .today
      .where.not(broker_order_id: nil)
      .left_joins(:charge)
      .where(order_charges: { id: nil })
      .includes(:api_configuration, :instrument)

    synced = 0
    failed = 0

    orders.group_by(&:api_configuration_id).each do |api_config_id, grouped_orders|
      api_config = grouped_orders.first.api_configuration
      api_client = Zerodha::ApiService.new(
        api_key: api_config.api_key,
        access_token: api_config.access_token,
        user_id: api_config.user_id,
        api_config_id: api_config.id
      )

      charge_params = grouped_orders.map { |order| build_charge_params(order) }

      api_client.orders_charges(charge_params)
      response = api_client.response

      if response[:status] == "success"
        response[:data].each_with_index do |charge_data, index|
          order = grouped_orders[index]
          begin
            persist_charge(order, charge_data)
            synced += 1
          rescue => e
            failed += 1
            log_job_error(e, order_id: order.id, api_configuration_id: api_config_id)
          end
        end
      else
        log_job_error(
          StandardError.new(response[:message] || "API error"),
          api_configuration_id: api_config_id,
          order_count: grouped_orders.size
        )
        failed += grouped_orders.size
      end
    rescue => e
      failed += grouped_orders.size
      log_job_error(e, api_configuration_id: api_config_id)
    end

    log_job_end(start_time: start_time, total: orders.size, synced: synced, failed: failed)
  end

  private

  def build_charge_params(order)
    {
      order_id: order.broker_order_id,
      exchange: order.exchange.upcase,
      tradingsymbol: order.instrument.symbol,
      transaction_type: order.transaction_type.upcase,
      variety: order.broker_params&.dig("variety") || "regular",
      product: PRODUCT_MAP[order.product_type],
      order_type: ORDER_TYPE_MAP[order.order_type],
      quantity: order.filled_quantity,
      average_price: order.average_price.to_f
    }
  end

  def persist_charge(order, data)
    charges = data[:charges] || {}
    gst = charges[:gst] || {}
    order.create_charge!(
      brokerage:                charges[:brokerage].to_d,
      transaction_tax:          charges[:transaction_tax].to_d,
      transaction_tax_type:     charges[:transaction_tax_type]&.downcase || "stt",
      exchange_turnover_charge: charges[:exchange_turnover_charge].to_d,
      sebi_turnover_charge:     charges[:sebi_turnover_charge].to_d,
      clearing_charge:          charges[:clearing_charge].to_d,
      stamp_duty:               charges[:stamp_duty].to_d,
      gst_igst:                 gst[:igst].to_d,
      gst_cgst:                 gst[:cgst].to_d,
      gst_sgst:                 gst[:sgst].to_d,
      gst_total:                gst[:total].to_d,
      total:                    charges[:total].to_d,
      broker_data:              data.to_h
    )
    Orders::OrderLogger.log(
      order:      order,
      event_type: "charges_synced",
      source:     "Orders::SyncChargesJob",
      message:    "Order charges synced — total ₹#{charges[:total].to_d.round(2)}",
      data:       { total_charges: charges[:total].to_d }
    )
  end
end
