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

      it "shows entry orders" do
        get orders_path(date_from: Date.current, date_to: Date.current)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(entry_order.instrument.symbol)
      end

      it "does not show other users' orders" do
        other_user = create(:user)
        other_order = create(:order, :placed, user: other_user)

        get orders_path
        expect(response.body).not_to include(other_order.instrument.symbol)
      end

      it "does not show exit orders as standalone rows" do
        get orders_path
        # Symbol appears twice per entry row: once in the cell and once in the chart modal title.
        # If exit_order were shown as a standalone row, count would be 4 (2 per row × 2 rows).
        expect(response.body.scan(entry_order.instrument.symbol).count).to eq(2)
      end

      context "date range filter" do
        let!(:old_entry_order) do
          create(:order, :completed, user: user, created_at: 2.days.ago)
        end

        it "filters by date range" do
          get orders_path(date_from: 3.days.ago.to_date, date_to: 1.day.ago.to_date)
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(old_entry_order.instrument.symbol)
          expect(response.body).not_to include(entry_order.instrument.symbol)
        end

        it "shows today's orders when date_from and date_to are today" do
          get orders_path(date_from: Date.current, date_to: Date.current)
          expect(response.body).to include(entry_order.instrument.symbol)
          expect(response.body).not_to include(old_entry_order.instrument.symbol)
        end
      end

      context "status filter" do
        let!(:completed_order) { create(:order, :completed, user: user) }

        it "filters by active status" do
          get orders_path(status: "active")
          expect(response).to have_http_status(:ok)
        end

        it "filters by completed status" do
          get orders_path(status: "completed")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(completed_order.instrument.symbol)
        end
      end

      context "side filter" do
        it "filters by buy side" do
          get orders_path(side: "buy")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(entry_order.instrument.symbol)
        end
      end

      it "paginates results" do
        create_list(:order, 26, :completed, user: user, created_at: 3.days.ago)

        get orders_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("pagy")
      end
    end
  end
end
