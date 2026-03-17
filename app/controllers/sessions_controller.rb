class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Try again later." }

  def new
    render layout: "landing"
  end

  def create
    if user = User.authenticate_by(params.permit(:email_address, :password))
      if !user.active?
        redirect_to new_session_path, alert: "Your account has been deactivated."
      elsif !user.email_verified?
        redirect_to new_session_path, alert: "Please verify your email before signing in. Check your inbox."
      else
        start_new_session_for user
        redirect_to after_authentication_url
      end
    else
      redirect_to new_session_path, alert: "Invalid email or password. Please try again."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
