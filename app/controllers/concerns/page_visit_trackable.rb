module PageVisitTrackable
  extend ActiveSupport::Concern

  SKIP_TRACKING_PREFIXES = %w[/admin /sidekiq /rails /up /zerodha /telegram /docs /auth /ai_assist].freeze

  included do
    after_action :track_page_visit
  end

  private

  def track_page_visit
    return unless request.get? || request.head?
    return if SKIP_TRACKING_PREFIXES.any? { |prefix| request.path.start_with?(prefix) }

    PageVisits::TrackJob.perform_async(
      "path"       => request.path,
      "ip_address" => request.ip,
      "user_agent" => request.user_agent,
      "referrer"   => request.referer,
      "user_id"    => Current.session&.user&.id,
      "session_id" => Current.session&.id
    )
  end
end
