require "rails_helper"

RSpec.describe "Zerodha::PostbackController", type: :request do
  let(:user) { create(:user, :admin) }
  let(:api_secret) { "test_api_secret" }
  let(:api_config) { create(:api_configuration, :authorized, user: user, api_secret: api_secret) }

  let(:order_id) { "240101000000001" }
  let(:order_timestamp) { "2026-03-27 10:00:00" }
  let(:checksum) { Digest::SHA2.hexdigest("#{order_id}#{order_timestamp}#{api_secret}") }

  let(:postback_body) do
    {
      order_id: order_id,
      order_timestamp: order_timestamp,
      status: "COMPLETE",
      checksum: checksum
    }.to_json
  end

  def post_postback(public_uid: user.public_uid, body: postback_body)
    post "/zerodha/postback/#{public_uid}",
         params: body,
         headers: { "CONTENT_TYPE" => "application/json" }
  end

  before do
    api_config # ensure created
    allow(ApiLog).to receive(:create)
  end

  describe "POST /zerodha/postback/:user_public_uid" do
    context "with valid postback" do
      it "returns 200 and enqueues ProcessPostbackJob" do
        post_postback

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq("status" => "ok")
        expect(Orders::ProcessPostbackJob).to have_enqueued_sidekiq_job(api_config.id, hash_including("order_id" => order_id))
      end
    end

    context "with unknown user public_uid" do
      it "returns 404" do
        post_postback(public_uid: "nonexistent0000")

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body).to include("status" => "error")
      end
    end

    context "when user has no zerodha api configuration" do
      let(:user_without_config) { create(:user) }

      it "returns 404" do
        post_postback(public_uid: user_without_config.public_uid)

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body).to include("status" => "error")
      end
    end

    context "when api configuration is not oauth authorized" do
      let(:api_config) { create(:api_configuration, user: user, api_secret: api_secret) }

      it "returns 401" do
        post_postback

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body).to include("status" => "error")
      end
    end

    context "with invalid checksum" do
      let(:postback_body) do
        {
          order_id: order_id,
          order_timestamp: order_timestamp,
          status: "COMPLETE",
          checksum: "bad_checksum"
        }.to_json
      end

      it "returns 403" do
        post_postback

        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body).to include("status" => "error")
      end
    end

    context "with invalid JSON body" do
      it "returns 400" do
        post_postback(body: "not json{{{")

        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body).to include("status" => "error")
      end
    end

    context "does not require authentication" do
      it "is accessible without a session" do
        post_postback

        expect(response).not_to have_http_status(:redirect)
      end
    end
  end
end
