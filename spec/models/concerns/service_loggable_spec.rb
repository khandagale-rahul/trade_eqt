# frozen_string_literal: true

require "rails_helper"

RSpec.describe ServiceLoggable do
  # Create a test service class that includes the concern
  let(:test_service_class) do
    Class.new do
      include ServiceLoggable

      def initialize
        @service_name = "test_service"
      end

      def run
        service_logger.info({ message: "Test message" })
      end
    end
  end

  describe ".service_logger" do
    it "returns a Logger instance" do
      expect(test_service_class.service_logger("test_service")).to be_a(Logger)
    end

    it "creates log directory if it doesn't exist" do
      allow(FileUtils).to receive(:mkdir_p)
      test_service_class.service_logger("test_service")
      expect(FileUtils).to have_received(:mkdir_p).with(Rails.root.join("log", "services").to_s)
    end

    it "returns the same logger instance on subsequent calls" do
      logger1 = test_service_class.service_logger("test_service")
      logger2 = test_service_class.service_logger("test_service")
      expect(logger1).to eq(logger2)
    end

    it "uses custom ServiceLogFormatter" do
      formatter = test_service_class.service_logger("test_service").formatter
      expect(formatter).to be_a(ServiceLoggable::ServiceLogFormatter)
    end
  end

  describe ".service_log_file_path" do
    it "returns correct path for service name" do
      expected_path = Rails.root.join("log", "services", "test_service.log").to_s
      expect(test_service_class.service_log_file_path("test_service")).to eq(expected_path)
    end
  end

  describe "#service_logger" do
    let(:service_instance) { test_service_class.new }

    it "returns a Logger instance" do
      expect(service_instance.service_logger).to be_a(Logger)
    end
  end

  describe ServiceLoggable::ServiceLogFormatter do
    let(:formatter) { ServiceLoggable::ServiceLogFormatter.new("test_service") }
    let(:timestamp) { Time.parse("2026-01-30 13:45:23") }

    it "formats string messages correctly" do
      output = formatter.call("INFO", timestamp, nil, "Test message")
      expect(output).to eq("[2026-01-30 13:45:23] [Test Service] [INFO] Test message\n")
    end

    it "formats hash messages with PID" do
      msg = { pid: 12345, message: "Starting service", batch: 1 }
      output = formatter.call("INFO", timestamp, nil, msg)
      expect(output).to include("[PID:12345]")
      expect(output).to include("Starting service")
      expect(output).to include("batch=1")
    end

    it "formats hash messages without PID" do
      msg = { message: "Processing", count: 42 }
      output = formatter.call("WARN", timestamp, nil, msg)
      expect(output).to include("Processing")
      expect(output).to include("count=42")
      expect(output).not_to include("[PID:")
    end
  end

  describe "helper methods" do
    let(:service_instance) { test_service_class.new }

    describe "#log_service_start" do
      it "logs start message with PID" do
        expect(service_instance.service_logger).to receive(:info).with(hash_including(
          message: "Starting service",
          pid: Process.pid
        ))
        service_instance.log_service_start
      end

      it "includes additional arguments" do
        expect(service_instance.service_logger).to receive(:info).with(hash_including(
          message: "Starting service",
          pid: Process.pid,
          batch: 1
        ))
        service_instance.log_service_start(batch: 1)
      end
    end

    describe "#log_service_stop" do
      it "logs stop message" do
        expect(service_instance.service_logger).to receive(:info).with(hash_including(
          message: "Service stopped",
          pid: Process.pid
        ))
        service_instance.log_service_stop
      end

      it "calculates and includes uptime" do
        start_time = Time.now - 5.seconds
        expect(service_instance.service_logger).to receive(:info).with(hash_including(
          uptime: /5\.\d+s/
        ))
        service_instance.log_service_stop(start_time: start_time)
      end

      it "includes additional data" do
        expect(service_instance.service_logger).to receive(:info).with(hash_including(
          messages_processed: 100
        ))
        service_instance.log_service_stop(messages_processed: 100)
      end
    end

    describe "#log_service_error" do
      let(:error) do
        begin
          raise StandardError, "Test error"
        rescue => e
          e
        end
      end

      it "logs error with message and class" do
        expect(service_instance.service_logger).to receive(:error).with(hash_including(
          message: "Service error",
          pid: Process.pid,
          error: "Test error",
          error_class: "StandardError"
        ))
        service_instance.log_service_error(error)
      end

      it "includes backtrace" do
        expect(service_instance.service_logger).to receive(:error).with(hash_including(
          backtrace: kind_of(String)
        ))
        service_instance.log_service_error(error)
      end

      it "includes additional data" do
        expect(service_instance.service_logger).to receive(:error).with(hash_including(
          batch: 1
        ))
        service_instance.log_service_error(error, batch: 1)
      end
    end

    describe "#log_info" do
      it "logs info message with PID" do
        expect(service_instance.service_logger).to receive(:info).with(hash_including(
          message: "Test message",
          pid: Process.pid
        ))
        service_instance.log_info("Test message")
      end
    end

    describe "#log_warn" do
      it "logs warn message with PID" do
        expect(service_instance.service_logger).to receive(:warn).with(hash_including(
          message: "Test warning",
          pid: Process.pid
        ))
        service_instance.log_warn("Test warning")
      end
    end

    describe "#log_error" do
      it "logs error message with PID" do
        expect(service_instance.service_logger).to receive(:error).with(hash_including(
          message: "Test error",
          pid: Process.pid
        ))
        service_instance.log_error("Test error")
      end
    end

    describe "#log_debug" do
      it "logs debug message with PID" do
        expect(service_instance.service_logger).to receive(:debug).with(hash_including(
          message: "Test debug",
          pid: Process.pid
        ))
        service_instance.log_debug("Test debug")
      end
    end
  end
end
