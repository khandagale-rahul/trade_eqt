class PublicController < ActionController::Base
  include Authentication
  include PageVisitTrackable
  allow_unauthenticated_access
  layout "public"
end
