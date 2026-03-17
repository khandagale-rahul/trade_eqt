class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 1.hour, only: %i[create resend_verification], with: -> { redirect_to new_session_path, alert: "Too many requests. Please try again later." }

  def new
    @user = User.new
    render layout: "landing"
  end

  def create
    @user = User.new(registration_params.merge(email_verified: false))

    if @user.save
      RegistrationsMailer.verify_email(@user).deliver_later
      redirect_to new_session_path, notice: "Account created! Please check your email to verify your account."
    else
      render :new, layout: false, status: :unprocessable_entity
    end
  end

  def verify
    user = User.find_by_token_for(:email_verification, params[:token])

    if user
      user.update!(email_verified: true)
      start_new_session_for user
      redirect_to dashboard_path, notice: "Email verified successfully! Welcome to TradeEqt."
    else
      redirect_to new_session_path, alert: "Invalid or expired verification link."
    end
  end

  def resend_verification
    user = User.find_by(email_address: params[:email_address])

    if user&.email_verified?
      redirect_to new_session_path, notice: "If that email exists and is unverified, we've sent a new verification email."
    else
      RegistrationsMailer.verify_email(user).deliver_later if user
      redirect_to new_session_path, notice: "If that email exists and is unverified, we've sent a new verification email."
    end
  end

  private

  def registration_params
    params.require(:user).permit(:full_name, :email_address, :password, :password_confirmation)
  end
end
