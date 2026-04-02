class PageVisits::TrackJob
  include Sidekiq::Job
  include JobLoggable

  sidekiq_options queue: :default, backtrace: true

  def perform(attrs = {})
    PageVisit.create!(
      path:       attrs["path"],
      ip_address: attrs["ip_address"],
      user_agent: attrs["user_agent"],
      referrer:   attrs["referrer"],
      user_id:    attrs["user_id"],
      session_id: attrs["session_id"]
    )
  rescue => e
    log_job_error(e, path: attrs["path"])
    raise
  end
end
