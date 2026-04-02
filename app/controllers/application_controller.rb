class ApplicationController < ActionController::Base
  include Authentication
  include Authorization
  include PageVisitTrackable
  include Pagy::Backend
  rescue_from ActiveRecord::RecordNotFound, with: :record_not_found
  before_action :set_paper_trail_whodunnit

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  def current_user
    Current.session&.user
  end

  def record_not_found
    respond_to do |format|
      format.html { render file: "#{Rails.root}/public/404.html", layout: false, status: :not_found }
      format.json { render json: { error: "Not found" }, status: :not_found }
      format.all { render head: :not_found }
    end
  end

end
