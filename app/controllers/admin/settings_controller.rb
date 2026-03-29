module Admin
  class SettingsController < ApplicationController
    require_admin

    def show
      @active_tab = params[:tab].presence_in(%w[notification broker]) || "notification"
      @api_configurations = current_user.api_configurations if @active_tab == "broker"
    end
  end
end
