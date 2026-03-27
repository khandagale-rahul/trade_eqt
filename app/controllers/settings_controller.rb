class SettingsController < ApplicationController
  require_non_admin

  def show
    @user = current_user
    @active_tab = params[:tab].presence_in(%w[profile notification linked_accounts broker]) || "profile"
    @api_configurations = current_user.api_configurations if @active_tab == "broker"
  end

  def update
    @user = current_user

    if password_change_requested?
      if @user.oauth_user?
        return redirect_to settings_path, alert: "Password changes are not available for Google sign-in accounts."
      end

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

  def connect_google
    session[:google_link] = true
    # OmniAuth does not provide route helpers, so use the literal path.
    redirect_to "/auth/google_oauth2", allow_other_host: false
  end

  def disconnect_google
    if current_user.password_digest.blank?
      return redirect_to settings_path(tab: "linked_accounts"), alert: "Set a password before disconnecting Google."
    end
    current_user.disconnect_google!
    redirect_to settings_path(tab: "linked_accounts"), notice: "Google account disconnected successfully."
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
