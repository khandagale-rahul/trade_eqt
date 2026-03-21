class Public::HomeController < PublicController
  def index
    redirect_to dashboard_path if authenticated?
  end

  def pricing
    @plans = Plan.active.ordered
  end
end
