require 'rails_helper'

RSpec.describe "Registrations", type: :request do
  describe "GET /registrations/new" do
    it "renders the signup form" do
      get new_registration_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Create your account")
    end
  end

  describe "POST /registrations" do
    let(:valid_params) do
      {
        user: {
          full_name: "Test User",
          email_address: "newuser@example.com",
          password: "ValidPass123!",
          password_confirmation: "ValidPass123!"
        }
      }
    end

    context "with valid params" do
      it "creates a new unverified user" do
        expect { post registrations_path, params: valid_params }.to change(User, :count).by(1)

        user = User.last
        expect(user.email_verified).to be false
        expect(user.full_name).to eq("Test User")
      end

      it "sends a verification email" do
        expect { post registrations_path, params: valid_params }
          .to have_enqueued_mail(RegistrationsMailer, :verify_email)
      end

      it "redirects to login with notice" do
        post registrations_path, params: valid_params
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("check your email")
      end
    end

    context "with invalid params" do
      it "does not create a user with missing fields" do
        expect { post registrations_path, params: { user: { full_name: "", email_address: "" } } }
          .not_to change(User, :count)
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it "does not create a user with mismatched password confirmation" do
        params = valid_params.deep_dup
        params[:user][:password_confirmation] = "Different123!"
        expect { post registrations_path, params: params }.not_to change(User, :count)
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it "does not create a user with duplicate email" do
        create(:user, email_address: "duplicate@example.com")
        params = valid_params.deep_dup
        params[:user][:email_address] = "duplicate@example.com"
        expect { post registrations_path, params: params }.not_to change(User, :count)
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe "GET /registrations/verify" do
    context "with a valid token" do
      let(:user) { create(:user, :unverified) }
      let(:token) { user.generate_token_for(:email_verification) }

      it "verifies the user and logs them in" do
        get verify_registrations_path(token: token)
        expect(user.reload.email_verified).to be true
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context "with an invalid token" do
      it "redirects with an error" do
        get verify_registrations_path(token: "invalid-token")
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("Invalid or expired")
      end
    end

    context "with an already-used token" do
      let(:user) { create(:user, :unverified) }

      it "fails because email_verified changed invalidates the token" do
        token = user.generate_token_for(:email_verification)
        user.update!(email_verified: true)

        get verify_registrations_path(token: token)
        expect(response).to redirect_to(new_session_path)
      end
    end
  end

  describe "POST /registrations/resend_verification" do
    it "sends verification email for unverified user" do
      user = create(:user, :unverified)
      expect { post resend_verification_registrations_path, params: { email_address: user.email_address } }
        .to have_enqueued_mail(RegistrationsMailer, :verify_email)
      expect(response).to redirect_to(new_session_path)
    end

    it "does not send email for verified user" do
      user = create(:user, email_verified: true)
      expect { post resend_verification_registrations_path, params: { email_address: user.email_address } }
        .not_to have_enqueued_mail(RegistrationsMailer, :verify_email)
    end

    it "returns same response for nonexistent email (prevents enumeration)" do
      post resend_verification_registrations_path, params: { email_address: "nonexistent@example.com" }
      expect(response).to redirect_to(new_session_path)
      follow_redirect!
      expect(response.body).to include("If that email exists")
    end
  end

  describe "login blocked for unverified user" do
    let(:user) { create(:user, :unverified, password: "ValidPass123!") }

    it "prevents login" do
      post session_path, params: { email_address: user.email_address, password: "ValidPass123!" }
      expect(response).to redirect_to(new_session_path)
      follow_redirect!
      expect(response.body).to include("verify your email")
    end
  end
end
