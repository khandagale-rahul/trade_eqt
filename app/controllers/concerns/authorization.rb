module Authorization
  extend ActiveSupport::Concern

  class_methods do
    def require_admin(**options)
      before_action :authorize_admin!, **options
    end

    def require_non_admin(**options)
      before_action :authorize_non_admin!, **options
    end
  end

  private

  def authorize_admin!
    redirect_to root_path, alert: "Access denied" unless current_user&.admin?
  end

  def authorize_non_admin!
    redirect_to root_path, alert: "Access denied" if current_user&.admin?
  end
end
