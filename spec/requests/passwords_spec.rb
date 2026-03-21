require 'rails_helper'

RSpec.describe "Passwords", type: :request do
  describe "GET /passwords/new" do
    it "renders the forgot password form" do
      get new_password_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Forgot your password?")
    end
  end

  describe "POST /passwords" do
    context "with a valid email" do
      let!(:user) { create(:user) }

      it "sends a reset email and redirects" do
        expect { post passwords_path, params: { email_address: user.email_address } }
          .to have_enqueued_mail(PasswordsMailer, :reset)
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("Password reset instructions sent")
      end
    end

    context "with an unknown email" do
      it "still redirects without revealing whether the email exists" do
        expect { post passwords_path, params: { email_address: "nobody@example.com" } }
          .not_to have_enqueued_mail(PasswordsMailer, :reset)
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("Password reset instructions sent")
      end
    end

    context "with an OAuth-only user (no local password)" do
      let!(:user) { create(:user, :oauth, email_address: "oauth@example.com") }

      it "does not send a reset email" do
        expect { post passwords_path, params: { email_address: user.email_address } }
          .not_to have_enqueued_mail(PasswordsMailer, :reset)
      end

      it "shows the same generic message to avoid leaking account type" do
        post passwords_path, params: { email_address: user.email_address }
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("Password reset instructions sent")
      end
    end
  end

  describe "GET /passwords/:token/edit" do
    context "with a valid token" do
      let(:user) { create(:user) }

      it "renders the reset password form" do
        token = user.password_reset_token
        get edit_password_path(token)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Set your new password")
      end
    end

    context "with an invalid token" do
      it "redirects with an error" do
        get edit_password_path("invalid-token")
        expect(response).to redirect_to(new_password_path)
        follow_redirect!
        expect(response.body).to include("invalid or has expired")
      end
    end
  end

  describe "PUT /passwords/:token" do
    let(:user) { create(:user, password: "OldPass123!") }
    let(:token) { user.password_reset_token }

    context "with matching passwords" do
      it "updates the password and destroys sessions" do
        user.sessions.create!

        put password_path(token), params: { password: "NewPass123!", password_confirmation: "NewPass123!" }
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("Password has been reset")
        expect(user.sessions.reload.count).to eq(0)
      end
    end

    context "with mismatched passwords" do
      it "redirects back with an error" do
        put password_path(token), params: { password: "NewPass123!", password_confirmation: "Different123!" }
        expect(response).to redirect_to(edit_password_path(token))
        follow_redirect!
        expect(response.body).to include("Passwords did not match")
      end
    end
  end
end
