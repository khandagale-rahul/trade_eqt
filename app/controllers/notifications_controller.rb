class NotificationsController < ApplicationController
  require_non_admin
  before_action :set_notifications, only: %i[ index show ]
  before_action :set_notification, only: %i[ show ]

  def index
    @notification_types = current_user.notifications.distinct.pluck(:type).compact.sort
    @active_tab = if params[:tab].present? && params[:tab].in?(@notification_types)
                    params[:tab]
    end
    @filter_date = params[:date].present? ? Date.parse(params[:date]) : Date.current

    @notifications = @notifications.where(type: @active_tab) if @active_tab.present?
    if @filter_date
      @notifications = @notifications.where(created_at: @filter_date.beginning_of_day..@filter_date.end_of_day)
    end
  rescue Date::Error
    @filter_date = nil
  end

  def show
  end

  private
    def set_notifications
      @notifications = current_user.notifications.order(created_at: :desc)
    end

    def set_notification
      @notification = @notifications.find_by!(public_uid: params.expect(:id))
    end
end
