module Zerodha
  class PostbackController < ApplicationController
    include IncomingApiLoggable

    skip_before_action :require_authentication
    skip_before_action :verify_authenticity_token

    before_action :parse_postback_body
    before_action :find_api_config
    before_action :verify_postback_authenticity

    def receive
      Orders::ProcessPostbackJob.perform_async(@api_config.id, @postback_data)
      render json: { status: "ok" }
    rescue => e
      Rails.logger.error "Postback processing error: #{e.class} - #{e.message}"
      ExceptionNotifier.notify(e)
      render json: { status: "error" }, status: :internal_server_error
    end

    private

    def incoming_log_endpoint
      "postback"
    end

    def parse_postback_body
      raw = request.raw_post
      @postback_data = JSON.parse(raw)
    rescue JSON::ParserError
      Rails.logger.warn "Postback received with unparseable body"
      render json: { status: "error", message: "Invalid request body" }, status: :bad_request
    end

    def find_api_config
      user = User.find_by(public_uid: params[:user_public_uid])

      unless user
        Rails.logger.warn "Postback received for unknown user: public_uid=#{params[:user_public_uid]}"
        render json: { status: "error", message: "Configuration not found" }, status: :not_found
        return
      end

      @api_config = ApiConfiguration.find_by(user: user, api_name: :zerodha)

      unless @api_config
        Rails.logger.warn "Postback received for unknown config: user_public_uid=#{params[:user_public_uid]}"
        render json: { status: "error", message: "Configuration not found" }, status: :not_found
        return
      end

      unless @api_config.oauth_authorized?
        Rails.logger.warn "Postback received for unauthorized config: #{@api_config.id}"
        render json: { status: "error", message: "Configuration not authorized" }, status: :unauthorized
      end
    end

    def verify_postback_authenticity
      checksum = @postback_data["checksum"].to_s
      order_id = @postback_data["order_id"].to_s
      order_timestamp = @postback_data["order_timestamp"].to_s

      expected = Digest::SHA2.hexdigest("#{order_id}#{order_timestamp}#{@api_config.api_secret}")

      unless ActiveSupport::SecurityUtils.secure_compare(expected, checksum)
        Rails.logger.warn "Postback checksum mismatch: order_id=#{order_id}, api_config_id=#{@api_config.id}"
        render json: { status: "error", message: "Invalid checksum" }, status: :forbidden
      end
    end
  end
end
