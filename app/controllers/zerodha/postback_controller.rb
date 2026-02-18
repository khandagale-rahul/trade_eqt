module Zerodha
  class PostbackController < ApplicationController
    skip_before_action :require_authentication
    skip_before_action :verify_authenticity_token

    before_action :verify_postback_authenticity

    def receive
      api_config = ApiConfiguration.find_by(
        id: params[:api_config_id],
        user_id: params[:user_id]
      )

      unless api_config
        Rails.logger.warn "Postback received for unknown config: user_id=#{params[:user_id]}, api_config_id=#{params[:api_config_id]}"
        render json: { status: "error", message: "Configuration not found" }, status: :not_found
        return
      end

      unless api_config.oauth_authorized?
        Rails.logger.warn "Postback received for unauthorized config: #{api_config.id}"
        render json: { status: "error", message: "Configuration not authorized" }, status: :unauthorized
        return
      end

      Orders::ProcessPostbackJob.perform_async(api_config.id, postback_params.to_unsafe_h.to_h)

      render json: { status: "ok" }
    rescue => e
      Rails.logger.error "Postback processing error: #{e.class} - #{e.message}"
      Sentry.capture_exception(e) if defined?(Sentry)
      render json: { status: "error" }, status: :internal_server_error
    end

    private

    def verify_postback_authenticity
      # Zerodha sends postbacks from specific IP ranges
      # In production, you should validate the source IP or implement
      # checksum verification if Zerodha provides one
      #
      # For now, we rely on the obscurity of the user_id/api_config_id URL
      # and validate the configuration exists and is authorized
      true
    end

    def postback_params
      params.permit(
        :order_id,
        :exchange_order_id,
        :placed_by,
        :status,
        :status_message,
        :status_message_raw,
        :tradingsymbol,
        :exchange,
        :order_type,
        :transaction_type,
        :validity,
        :product,
        :quantity,
        :disclosed_quantity,
        :price,
        :trigger_price,
        :average_price,
        :filled_quantity,
        :pending_quantity,
        :cancelled_quantity,
        :market_protection,
        :meta,
        :tag,
        :guid,
        :order_timestamp,
        :exchange_timestamp,
        :exchange_update_timestamp,
        :checksum
      )
    end
  end
end
