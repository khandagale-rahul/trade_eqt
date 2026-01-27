module Admin
  class SettingsController < ApplicationController
    require_admin

    def show
    end

    def telegram_webhook_info
      service = Notifications::Telegram::ApiService.new
      result = service.get_webhook_info

      if result[:success]
        render json: { success: true, data: result[:data] }
      else
        render json: { success: false, error: result[:error] }, status: :unprocessable_entity
      end
    end

    def set_telegram_webhook
      webhook_secret = Rails.application.credentials.dig(:telegram, :webhook_secret)
      host_url = Rails.application.credentials.dig(:host_url)

      full_url = "#{host_url}/telegram/webhook/#{webhook_secret}"

      service = Notifications::Telegram::ApiService.new
      result = service.set_webhook(url: full_url, secret_token: webhook_secret)

      if result[:success]
        redirect_to admin_settings_path, notice: "Webhook set successfully!"
      else
        redirect_to admin_settings_path, alert: "Failed to set webhook: #{result[:error]}"
      end
    end

    def delete_telegram_webhook
      service = Notifications::Telegram::ApiService.new
      result = service.delete_webhook

      if result[:success]
        redirect_to admin_settings_path, notice: "Webhook deleted successfully!"
      else
        redirect_to admin_settings_path, alert: "Failed to delete webhook: #{result[:error]}"
      end
    end
  end
end
