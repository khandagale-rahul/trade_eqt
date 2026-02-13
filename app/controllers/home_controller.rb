class HomeController < ApplicationController
  allow_unauthenticated_access
  layout "landing"

  def index
    redirect_to dashboard_path if authenticated?
  end

  def pricing
  end
end
