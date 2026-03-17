require "rails_helper"

RSpec.describe "Orders", type: :request do
  let(:user) { create(:user) }

  before do
    # Reset Rack::Attack cache to avoid rate limiting across examples
    Rack::Attack.cache.store.clear
  end

  def sign_in(sign_in_user)
    post session_path, params: { email_address: sign_in_user.email_address, password: "ValidPassword123!" }
  end

  describe "GET /orders" do
    context "when not authenticated" do
      it "redirects to login" do
        get orders_path
        expect(response).to redirect_to(new_session_path)
      end
    end

    context "when authenticated as admin" do
      let(:admin) { create(:user, :admin) }

      it "redirects with access denied" do
        sign_in(admin)
        get orders_path
        expect(response).to redirect_to(root_path)
      end
    end

    context "when authenticated as non-admin" do
      before { sign_in(user) }

      let!(:entry_order) { create(:order, :placed, user: user) }
      let!(:exit_order) { create(:order, :placed, :sell, user: user, parent_order: entry_order) }

      it "returns success" do
        get orders_path
        expect(response).to have_http_status(:ok)
      end

      context "today tab" do
        it "shows today's entry orders" do
          get orders_path(tab: "today")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(entry_order.instrument.symbol)
        end

        it "does not show other users' orders" do
          other_user = create(:user)
          other_order = create(:order, :placed, user: other_user)

          get orders_path(tab: "today")
          expect(response.body).not_to include(other_order.instrument.symbol)
        end

        it "does not show exit orders as standalone rows" do
          get orders_path(tab: "today")
          # Symbol appears twice per entry row: once in the cell and once in the chart modal title.
          # If exit_order were shown as a standalone row, count would be 4 (2 per row × 2 rows).
          expect(response.body.scan(entry_order.instrument.symbol).count).to eq(2)
        end

        it "is the default tab" do
          get orders_path
          expect(response.body).to include("page-tab active")
          expect(response.body).to include("Today")
        end

        it "falls back to today for invalid tab param" do
          get orders_path(tab: "invalid")
          expect(response).to have_http_status(:ok)
        end
      end

      context "history tab" do
        let!(:old_entry_order) do
          create(:order, :completed, user: user, created_at: 2.days.ago)
        end

        it "shows past orders" do
          get orders_path(tab: "history")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(old_entry_order.instrument.symbol)
        end

        it "does not show today's orders" do
          get orders_path(tab: "history")
          expect(response.body).not_to include(entry_order.instrument.symbol)
        end

        it "paginates results" do
          create_list(:order, 26, :completed, user: user, created_at: 3.days.ago)

          get orders_path(tab: "history")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include("pagy")
        end
      end
    end
  end
end
