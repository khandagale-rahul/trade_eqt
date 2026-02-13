# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin::Reports", type: :request do
  before do
    Rack::Attack.cache.store.clear
  end

  def sign_in(sign_in_user)
    post session_path, params: { email_address: sign_in_user.email_address, password: "ValidPassword123!" }
  end

  describe "GET /admin/reports/missing_candles" do
    context "when not authenticated" do
      it "redirects to login" do
        get missing_candles_admin_reports_path
        expect(response).to redirect_to(new_session_path)
      end
    end

    context "when authenticated as non-admin" do
      let(:user) { create(:user) }

      before { sign_in(user) }

      it "redirects with access denied" do
        get missing_candles_admin_reports_path
        expect(response).to redirect_to(root_path)
      end
    end

    context "when authenticated as admin" do
      let(:admin) { create(:user, :admin) }

      before { sign_in(admin) }

      it "returns success" do
        get missing_candles_admin_reports_path
        expect(response).to have_http_status(:ok)
      end

      it "renders the missing candles report" do
        get missing_candles_admin_reports_path
        expect(response.body).to include("Missing Candles Report")
      end

      context "with a date parameter" do
        let(:date) { "2026-02-09" } # Monday

        it "uses the provided date" do
          get missing_candles_admin_reports_path, params: { date: date }

          expect(response).to have_http_status(:ok)
          expect(response.body).to include("Missing Candles Report")
        end
      end

      context "with a non-trading day" do
        let(:date) { "2026-02-07" } # Saturday

        it "shows non-trading day message" do
          get missing_candles_admin_reports_path, params: { date: date }

          expect(response).to have_http_status(:ok)
          expect(response.body).to include("is not a trading day")
        end
      end
    end
  end
end
