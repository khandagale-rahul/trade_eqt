require "rails_helper"

RSpec.describe "Instruments", type: :request do
  let(:user) { create(:user) }
  let(:instrument) { create(:instrument) }

  before do
    Rack::Attack.cache.store.clear
  end

  def sign_in(sign_in_user)
    post session_path, params: { email_address: sign_in_user.email_address, password: "ValidPassword123!" }
  end

  describe "GET /instruments/:id" do
    context "when not authenticated" do
      it "redirects to login" do
        get instrument_path(instrument)
        expect(response).to redirect_to(new_session_path)
      end
    end

    context "when authenticated" do
      before { sign_in(user) }

      it "returns success" do
        get instrument_path(instrument)
        expect(response).to have_http_status(:ok)
      end

      it "displays the instrument name" do
        get instrument_path(instrument)
        expect(response.body).to include(instrument.name)
      end

      context "with candle data" do
        let!(:candle) do
          create(:instruments_historical_candle,
            instrument: instrument,
            interval: "day",
            timestamp: 1.day.ago,
            open: 100.5,
            high: 110.25,
            low: 95.0,
            close: 105.75,
            volume: 500_000)
        end

        it "includes candle data in the response" do
          get instrument_path(instrument)
          expect(response.body).to include("candlestick-chart")
          expect(response.body).to include("100.5")
        end
      end

      context "without candle data" do
        it "shows empty state message" do
          get instrument_path(instrument)
          expect(response.body).to include("No candle data available")
        end
      end

      context "with interval param" do
        let!(:candle_5min) do
          create(:instruments_historical_candle, :five_minute,
            instrument: instrument,
            timestamp: 1.hour.ago)
        end

        it "loads candles for the specified interval" do
          get instrument_path(instrument, interval: "5minute")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include("candlestick-chart")
        end

        it "falls back to day for an invalid interval" do
          get instrument_path(instrument, interval: "invalid")
          expect(response).to have_http_status(:ok)
          expect(response.body).to include("No candle data available")
        end
      end

      context "interval selector" do
        it "renders interval buttons" do
          get instrument_path(instrument)
          expect(response.body).to include("Day")
          expect(response.body).to include("15 Min")
          expect(response.body).to include("5 Min")
        end

        it "highlights the active interval" do
          get instrument_path(instrument, interval: "5minute")
          expect(response.body).to include("btn-primary")
        end
      end
    end
  end
end
