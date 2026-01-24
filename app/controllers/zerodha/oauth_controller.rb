module Zerodha
  class OauthController < ApplicationController
    ALLOWED_OAUTH_HOSTS = [ "kite.zerodha.com" ].freeze

    before_action :set_api_configuration, only: [ :authorize ]

    def authorize
      unless @api_configuration.api_name == "zerodha"
        redirect_to root_path, alert: "OAuth is only available for Zerodha configurations."
        return
      end

      state = SecureRandom.hex(32)

      session[:oauth_state] = state
      session[:oauth_api_config_id] = @api_configuration.id

      @api_configuration.update(oauth_state: state)

      authorization_url = ::Zerodha::OauthService.build_authorization_url(
        @api_configuration.api_key,
        state
      )

      # Validate redirect URL to prevent open redirect attacks
      uri = URI.parse(authorization_url)
      unless ALLOWED_OAUTH_HOSTS.include?(uri.host)
        Rails.logger.error "Invalid OAuth host attempted: #{uri.host}"
        redirect_to root_path, alert: "Invalid OAuth provider."
        return
      end

      redirect_to authorization_url, allow_other_host: true
    end

    def callback
      state = params[:state]

      unless state.present? && state == session[:oauth_state]
        redirect_to root_path, alert: "Invalid OAuth state. Please try again."
        return
      end

      api_config_id = session[:oauth_api_config_id]
      api_configuration = current_user.api_configurations.find_by(id: api_config_id, oauth_state: params[:state])

      unless api_configuration
        redirect_to root_path, alert: "API configuration not found."
        return
      end

      result = ::Zerodha::OauthService.exchange_token(
        api_configuration.api_key,
        api_configuration.api_secret,
        params[:request_token]
      )

      if result[:success]
        token_expires_at = ::Zerodha::OauthService.calculate_expiry

        api_configuration.update(
          access_token: result[:access_token],
          token_expires_at: token_expires_at,
          oauth_authorized_at: Time.current,
          oauth_state: nil
        )

        session.delete(:oauth_state)
        session.delete(:oauth_api_config_id)

        redirect_to root_path, notice: "Successfully authorized with Zerodha!"
      else
        Rails.logger.error "OAuth authorization failed: #{result[:error]}"
        Sentry.capture_message("OAuth authorization failed", extra: { error: result[:error] }) if defined?(Sentry)
        redirect_to root_path, alert: "Authorization failed. Please try again."
      end
    rescue => e
      Rails.logger.error "OAuth exception: #{e.class} - #{e.message}"
      Sentry.capture_exception(e) if defined?(Sentry)
      redirect_to root_path, alert: "An error occurred. Please try again."
    end

    private

    def set_api_configuration
      @api_configuration = current_user.api_configurations.find_by(id: params[:id])
      record_not_found unless @api_configuration
    end
  end
end
