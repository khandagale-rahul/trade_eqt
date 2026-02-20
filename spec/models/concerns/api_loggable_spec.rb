# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApiLoggable do
  let(:test_class) do
    Class.new do
      include ApiLoggable

      attr_reader :user_id_value, :api_config_id_value

      def initialize(user_id: nil, api_config_id: nil)
        @user_id_value = user_id
        @api_config_id_value = api_config_id
      end

      # Expose logged_request for testing
      def execute_logged_request(**args)
        logged_request(**args)
      end

      private

      def log_user_id
        @user_id_value
      end

      def log_api_config_id
        @api_config_id_value
      end
    end
  end

  let(:service) { test_class.new(user_id: 1, api_config_id: 2) }
  let(:url) { "https://api.kite.trade/orders/regular" }
  let(:headers) { { "Authorization": "token apikey:accesstoken", "Content-Type": "application/json" } }

  describe "#logged_request" do
    context "when request succeeds" do
      before do
        stub_request(:post, url)
          .to_return(status: 200, body: '{"status":"success","data":{"order_id":"123"}}', headers: { "Content-Type" => "application/json" })
      end

      it "returns the RestClient response" do
        response = service.execute_logged_request(
          method: :post, url: url, endpoint: "place_order",
          headers: headers, payload: { tradingsymbol: "RELIANCE", quantity: 1 },
          context: { order_id: 10, strategy_id: 5 }
        )

        expect(response.code).to eq(200)
      end

      it "creates an ApiLog record" do
        expect {
          service.execute_logged_request(
            method: :post, url: url, endpoint: "place_order",
            headers: headers, payload: { tradingsymbol: "RELIANCE", quantity: 1 },
            context: { order_id: 10, strategy_id: 5 }
          )
        }.to change(ApiLog, :count).by(1)

        log = ApiLog.last
        expect(log.direction).to eq("outgoing")
        expect(log.service).to eq("zerodha")
        expect(log.endpoint).to eq("place_order")
        expect(log.request_method).to eq("POST")
        expect(log.request_url).to eq(url)
        expect(log.response_status).to eq(200)
        expect(log.duration_ms).to be > 0
        expect(log.user_id).to eq(1)
        expect(log.api_config_id).to eq(2)
        expect(log.order_id).to eq(10)
        expect(log.strategy_id).to eq(5)
        expect(log.log_level).to eq("info")
      end

      it "filters sensitive parameters" do
        service.execute_logged_request(
          method: :post, url: url, endpoint: "place_order",
          headers: headers, payload: { tradingsymbol: "RELIANCE", quantity: 1, api_key: "secret123" },
          context: {}
        )

        log = ApiLog.last
        expect(log.request_headers["Authorization"]).to eq("[FILTERED]")
        expect(log.request_body["api_key"]).to eq("[FILTERED]")
      end
    end

    context "when request fails with RestClient error" do
      before do
        stub_request(:post, url)
          .to_return(status: 400, body: '{"status":"error","message":"Invalid order"}', headers: {})
      end

      it "re-raises the exception" do
        expect {
          service.execute_logged_request(
            method: :post, url: url, endpoint: "place_order",
            headers: headers, payload: { tradingsymbol: "RELIANCE" },
            context: {}
          )
        }.to raise_error(RestClient::BadRequest)
      end

      it "creates an ApiLog record with error details" do
        begin
          service.execute_logged_request(
            method: :post, url: url, endpoint: "place_order",
            headers: headers, payload: { tradingsymbol: "RELIANCE" },
            context: {}
          )
        rescue RestClient::BadRequest
          # expected
        end

        log = ApiLog.last
        expect(log.response_status).to eq(400)
        expect(log.error_class).to eq("RestClient::BadRequest")
        # error_class present triggers "error" classification
        expect(log.log_level).to eq("error")
      end
    end

    context "when request fails with network error" do
      before do
        stub_request(:post, url).to_timeout
      end

      it "re-raises the exception" do
        expect {
          service.execute_logged_request(
            method: :post, url: url, endpoint: "place_order",
            headers: headers, context: {}
          )
        }.to raise_error(RestClient::Exceptions::OpenTimeout)
      end

      it "creates an error ApiLog record with no response status" do
        begin
          service.execute_logged_request(
            method: :post, url: url, endpoint: "place_order",
            headers: headers, context: {}
          )
        rescue RestClient::Exceptions::OpenTimeout
          # expected
        end

        log = ApiLog.last
        expect(log.response_status).to be_nil
        expect(log.error_class).to eq("RestClient::Exceptions::OpenTimeout")
        expect(log.log_level).to eq("error")
      end
    end

    context "when MongoDB write fails" do
      before do
        stub_request(:post, url)
          .to_return(status: 200, body: '{"status":"success"}', headers: {})
        allow(ApiLog).to receive(:create).and_raise(Mongo::Error::SocketError, "connection refused")
      end

      it "returns the response without raising" do
        response = service.execute_logged_request(
          method: :post, url: url, endpoint: "place_order",
          headers: headers, context: {}
        )

        expect(response.code).to eq(200)
      end
    end
  end
end
