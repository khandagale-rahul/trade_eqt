class NotificationsController < ApplicationController
  before_action :set_notifications, only: %i[ index show ]
  before_action :set_notification, only: %i[ show ]

  def index
  end

  def show
  end

  private
    def set_notifications
      @notifications = current_user.notifications
    end

    def set_notification
      @notification = @notifications.find_by!(public_uid: params.expect(:id))
    end
end
