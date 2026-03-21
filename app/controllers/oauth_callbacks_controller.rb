class OauthCallbacksController < ApplicationController
  allow_unauthenticated_access only: %i[ create failure ]

  def create
    auth = request.env["omniauth.auth"]

    if session.delete(:google_link) && authenticated?
      link_google_to_current_user(auth)
    else
      sign_in_with_google(auth)
    end
  end

  def failure
    if session.delete(:google_link) && authenticated?
      redirect_to settings_path(tab: "linked_accounts"), alert: "Google connection failed. Please try again."
    else
      redirect_to new_session_path, alert: "Google sign-in failed. Please try again."
    end
  end

  private

  def link_google_to_current_user(auth)
    if auth.info.email != current_user.email_address
      return redirect_to settings_path(tab: "linked_accounts"),
        alert: "The Google account email does not match your account email."
    end

    current_user.update!(provider: auth.provider, uid: auth.uid)
    redirect_to settings_path(tab: "linked_accounts"), notice: "Google account connected successfully."
  rescue ActiveRecord::RecordInvalid
    redirect_to settings_path(tab: "linked_accounts"), alert: "Could not connect Google account. Please try again."
  end

  def sign_in_with_google(auth)
    user = User.find_or_create_from_oauth(auth)

    if !user.active?
      redirect_to new_session_path, alert: "Your account has been deactivated."
    else
      # Preserve return URL across session reset, then regenerate session to
      # prevent session fixation attacks.
      return_to = session.delete(:return_to_after_authenticating)
      reset_session
      session[:return_to_after_authenticating] = return_to if return_to
      start_new_session_for user
      redirect_to after_authentication_url
    end
  rescue User::EmailPasswordAccountExists
    redirect_to new_session_path, alert: "An account with this email already exists. Please sign in with your email and password."
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("OAuth user creation failed: #{e.message}")
    redirect_to new_session_path, alert: "Could not sign in with Google. Please try again."
  end
end
