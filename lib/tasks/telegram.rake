namespace :telegram do
  namespace :webhook do
    desc "Set Telegram webhook URL (pass URL=https://your-domain.com)"
    task set: :environment do
      url = ENV["URL"]
      abort "Error: URL environment variable is required" if url.blank?

      webhook_secret = Rails.application.credentials.dig(:telegram, :webhook_secret)
      full_url = "#{url}/telegram/webhook/#{webhook_secret}"

      service = Notifications::Telegram::ApiService.new
      result = service.set_webhook(url: full_url, secret_token: webhook_secret)

      if result[:success]
        puts "Webhook set successfully!"
        puts "URL: #{full_url}"
      else
        puts "Failed to set webhook: #{result[:error]}"
        exit 1
      end
    end

    desc "Delete Telegram webhook"
    task delete: :environment do
      service = Notifications::Telegram::ApiService.new
      result = service.delete_webhook

      if result[:success]
        puts "Webhook deleted successfully!"
      else
        puts "Failed to delete webhook: #{result[:error]}"
        exit 1
      end
    end

    desc "Get current Telegram webhook info"
    task info: :environment do
      service = Notifications::Telegram::ApiService.new
      result = service.get_webhook_info

      if result[:success]
        data = result[:data]
        puts "Webhook Info:"
        puts "  URL: #{data['url'].presence || '(not set)'}"
        puts "  Has custom certificate: #{data['has_custom_certificate']}"
        puts "  Pending update count: #{data['pending_update_count']}"
        puts "  Last error date: #{data['last_error_date'] ? Time.at(data['last_error_date']) : 'None'}"
        puts "  Last error message: #{data['last_error_message'] || 'None'}"
      else
        puts "Failed to get webhook info: #{result[:error]}"
        exit 1
      end
    end
  end
end
