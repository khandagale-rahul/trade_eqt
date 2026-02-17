class RegistrationsMailer < ApplicationMailer
  def verify_email(user)
    @user = user
    @verify_url = verify_registrations_url(token: user.generate_token_for(:email_verification))
    mail subject: "Verify your email address", to: user.email_address
  end
end
