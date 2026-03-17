class SettingsController < ApplicationController
  require_non_admin

  def show
    @user = current_user
    @active_tab = params[:tab].presence_in(%w[profile notification]) || "profile"
  end

  def update
    @user = current_user

    if password_change_requested?
      unless @user.authenticate(params[:user][:current_password])
        @user.errors.add(:current_password, "is incorrect")
        return render :show, status: :unprocessable_entity
      end
    end

    if @user.update(user_params)
      redirect_to settings_path, notice: "Profile updated successfully."
    else
      render :show, status: :unprocessable_entity
    end
  end

  def connect_telegram
    current_user.generate_telegram_connect_token!
    redirect_to current_user.telegram_connect_url, allow_other_host: true
  end

  def disconnect_telegram
    current_user.disconnect_telegram!
    redirect_to settings_path(tab: "notification"), notice: "Telegram disconnected successfully."
  end

  private

  def user_params
    permitted = params.require(:user).permit(:full_name, :password, :password_confirmation)
    # Only include password params if user is changing password
    if permitted[:password].blank?
      permitted.except(:password, :password_confirmation)
    else
      permitted
    end
  end

  def password_change_requested?
    params[:user][:password].present?
  end
end
