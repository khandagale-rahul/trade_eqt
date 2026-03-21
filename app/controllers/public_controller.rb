class PublicController < ActionController::Base
  include Authentication
  allow_unauthenticated_access
  layout "public"
end
