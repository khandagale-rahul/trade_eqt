require 'rails_helper'

RSpec.describe "OauthCallbacks", type: :request do
  let(:auth_hash) do
    OmniAuth::AuthHash.new({
      provider: "google_oauth2",
      uid: "google_uid_123",
      info: {
        email: "oauth@example.com",
        name: "OAuth User"
      }
    })
  end

  before do
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = auth_hash
  end

  after do
    OmniAuth.config.test_mode = false
    OmniAuth.config.mock_auth[:google_oauth2] = nil
  end

  describe "GET /auth/google_oauth2/callback" do
    before { OmniAuth.config.mock_auth[:google_oauth2] = auth_hash }

    context "with a new user" do
      it "creates a new user" do
        expect {
          get "/auth/google_oauth2/callback"
        }.to change(User, :count).by(1)
      end

      it "creates user with correct attributes" do
        get "/auth/google_oauth2/callback"
        user = User.find_by(email_address: "oauth@example.com")
        expect(user).to be_present
        expect(user.provider).to eq("google_oauth2")
        expect(user.email_verified).to be true
        expect(user.password_digest).to be_nil
      end

      it "logs the user in and redirects to dashboard" do
        get "/auth/google_oauth2/callback"
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context "with a returning OAuth user" do
      let!(:existing) { create(:user, :oauth, uid: "google_uid_123", email_address: "oauth@example.com") }

      it "does not create a new user" do
        expect { get "/auth/google_oauth2/callback" }.not_to change(User, :count)
      end

      it "logs in and redirects to dashboard" do
        get "/auth/google_oauth2/callback"
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context "with an existing email/password user with the same email" do
      let!(:existing) { create(:user, email_address: "oauth@example.com") }

      it "does not create a new user" do
        expect { get "/auth/google_oauth2/callback" }.not_to change(User, :count)
      end

      it "does not link OAuth identity to the existing user" do
        get "/auth/google_oauth2/callback"
        expect(existing.reload.provider).to be_nil
      end

      it "redirects to login with an appropriate alert" do
        get "/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("sign in with your email and password")
      end
    end

    context "with a deactivated user" do
      let!(:existing) { create(:user, :oauth, uid: "google_uid_123", email_address: "oauth@example.com", active: false) }

      it "redirects to login with alert" do
        get "/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_session_path)
        follow_redirect!
        expect(response.body).to include("deactivated")
      end
    end
  end

  describe "GET /auth/failure" do
    it "redirects to login with alert" do
      get "/auth/failure"
      expect(response).to redirect_to(new_session_path)
      follow_redirect!
      expect(response.body).to include("sign-in failed")
    end
  end

  describe "Google account linking (authenticated user)" do
    let(:user) { create(:user, email_address: "oauth@example.com") }

    before do
      # Log in
      post session_path, params: { email_address: user.email_address, password: "ValidPassword123!" }
      # Trigger connect_google to set session[:google_link] = true
      # (this redirects to /auth/google_oauth2, but we don't follow it)
      get connect_google_settings_path
    end

    context "when Google email matches current user email" do
      it "links the Google account and redirects to linked accounts tab" do
        get "/auth/google_oauth2/callback"
        user.reload
        expect(user.provider).to eq("google_oauth2")
        expect(user.uid).to eq("google_uid_123")
        expect(response).to redirect_to(settings_path(tab: "linked_accounts"))
      end

      it "does not create a new user" do
        expect { get "/auth/google_oauth2/callback" }.not_to change(User, :count)
      end
    end

    context "when Google email does not match current user email" do
      let(:other_auth) do
        OmniAuth::AuthHash.new({ provider: "google_oauth2", uid: "google_uid_123",
                                 info: { email: "different@gmail.com", name: "Someone Else" } })
      end

      before { OmniAuth.config.mock_auth[:google_oauth2] = other_auth }

      it "does not link and redirects with alert" do
        get "/auth/google_oauth2/callback"
        user.reload
        expect(user.provider).to be_nil
        expect(response).to redirect_to(settings_path(tab: "linked_accounts"))
        follow_redirect!
        expect(response.body).to include("does not match")
      end
    end
  end
end
