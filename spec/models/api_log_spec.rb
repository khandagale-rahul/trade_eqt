# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApiLog, type: :model do
  describe "fields" do
    subject { described_class.new }

    it "has all expected fields" do
      expect(subject).to respond_to(
        :direction, :request_method, :request_url,
        :request_headers, :request_body, :request_params,
        :response_status, :response_headers, :response_body,
        :duration_ms, :requested_at,
        :service, :endpoint, :log_level,
        :user_id, :strategy_id, :order_id, :api_config_id,
        :correlation_id, :job_id,
        :error_class, :error_message,
        :tags, :ip_address, :expires_at
      )
    end

    it "defaults tags to empty array" do
      expect(subject.tags).to eq([])
    end

    it "defaults request_headers to empty hash" do
      expect(subject.request_headers).to eq({})
    end
  end

  describe "scopes" do
    before do
      ApiLog.create!(direction: "incoming", service: "zerodha", endpoint: "postback", log_level: "info", expires_at: 30.days.from_now)
      ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order", log_level: "error", error_class: "RestClient::InternalServerError", expires_at: 90.days.from_now)
      ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "get_positions", log_level: "warn", response_status: 429, expires_at: 60.days.from_now)
    end

    it ".incoming returns only incoming logs" do
      expect(ApiLog.incoming.count).to eq(1)
      expect(ApiLog.incoming.first.direction).to eq("incoming")
    end

    it ".outgoing returns only outgoing logs" do
      expect(ApiLog.outgoing.count).to eq(2)
    end

    it ".errors returns only error logs" do
      expect(ApiLog.errors.count).to eq(1)
      expect(ApiLog.errors.first.endpoint).to eq("place_order")
    end

    it ".warnings returns only warn logs" do
      expect(ApiLog.warnings.count).to eq(1)
    end

    it ".for_service filters by service" do
      expect(ApiLog.for_service("zerodha").count).to eq(3)
      expect(ApiLog.for_service("other").count).to eq(0)
    end

    it ".for_endpoint filters by endpoint" do
      expect(ApiLog.for_endpoint("postback").count).to eq(1)
    end

    it ".recent orders by created_at desc" do
      logs = ApiLog.recent.to_a
      expect(logs).to eq(logs.sort_by { |l| l.created_at }.reverse)
    end
  end

  describe "scopes with domain IDs" do
    before do
      ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                     user_id: 1, order_id: 10, strategy_id: 100, log_level: "info", expires_at: 30.days.from_now)
      ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "cancel_order",
                     user_id: 2, order_id: 20, strategy_id: 200, log_level: "info", expires_at: 30.days.from_now)
    end

    it ".for_user filters by user_id" do
      expect(ApiLog.for_user(1).count).to eq(1)
    end

    it ".for_order filters by order_id" do
      expect(ApiLog.for_order(10).count).to eq(1)
    end

    it ".for_strategy filters by strategy_id" do
      expect(ApiLog.for_strategy(100).count).to eq(1)
    end
  end

  describe ".date_range" do
    before do
      ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                     log_level: "info", expires_at: 30.days.from_now, created_at: 3.days.ago)
      ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "cancel_order",
                     log_level: "info", expires_at: 30.days.from_now, created_at: 1.day.ago)
    end

    it "filters by date range" do
      expect(ApiLog.date_range(2.days.ago, Time.current).count).to eq(1)
    end

    it "handles nil boundaries" do
      expect(ApiLog.date_range(nil, nil).count).to eq(2)
    end
  end

  describe "log level classification (before_create)" do
    it "sets level to error when error_class is present" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           error_class: "RestClient::InternalServerError", error_message: "500 Internal Server Error")
      expect(log.log_level).to eq("error")
    end

    it "sets level to error when response_status >= 500" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_status: 502)
      expect(log.log_level).to eq("error")
    end

    it "sets level to warn when response_status >= 400" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_status: 429)
      expect(log.log_level).to eq("warn")
    end

    it "sets level to warn when duration > 2000ms" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_status: 200, duration_ms: 2500.0)
      expect(log.log_level).to eq("warn")
    end

    it "sets level to info for normal responses" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_status: 200, duration_ms: 150.0)
      expect(log.log_level).to eq("info")
    end
  end

  describe "TTL expires_at (before_create)" do
    it "sets 90-day expiry for error logs" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           error_class: "StandardError")
      expect(log.expires_at).to be_within(1.minute).of(90.days.from_now)
    end

    it "sets 60-day expiry for warn logs" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_status: 429)
      expect(log.expires_at).to be_within(1.minute).of(60.days.from_now)
    end

    it "sets 30-day expiry for info logs" do
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_status: 200)
      expect(log.expires_at).to be_within(1.minute).of(30.days.from_now)
    end
  end

  describe "response body truncation (before_create)" do
    it "truncates response_body exceeding 16KB" do
      long_body = "x" * 20_000
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_body: long_body, response_status: 200)
      expect(log.response_body.bytesize).to be <= 16.kilobytes
    end

    it "does not truncate response_body under 16KB" do
      body = '{"status":"success","data":{"order_id":"123"}}'
      log = ApiLog.create!(direction: "outgoing", service: "zerodha", endpoint: "place_order",
                           response_body: body, response_status: 200)
      expect(log.response_body).to eq(body)
    end
  end
end
