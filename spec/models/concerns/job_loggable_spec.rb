# frozen_string_literal: true

require "rails_helper"

RSpec.describe JobLoggable do
  # Create a test job class that includes the concern
  let(:test_job_class) do
    Class.new do
      include Sidekiq::Job
      include JobLoggable

      def self.name
        "TestJob"
      end

      def perform
        job_logger.info({ message: "Test message" })
      end
    end
  end

  let(:namespaced_job_class) do
    # Simulate a namespaced job like Strategies::ScanEntryRuleJob
    stub_const("Strategies::TestJob", Class.new do
      include Sidekiq::Job
      include JobLoggable

      def perform
        job_logger.info({ message: "Namespaced test" })
      end
    end)
  end

  describe ".job_logger" do
    it "returns a Logger instance" do
      expect(test_job_class.job_logger).to be_a(Logger)
    end

    it "creates log directory if it doesn't exist" do
      allow(FileUtils).to receive(:mkdir_p)
      test_job_class.job_logger
      expect(FileUtils).to have_received(:mkdir_p).with(Rails.root.join("log", "sidekiq").to_s)
    end

    it "returns the same logger instance on subsequent calls" do
      logger1 = test_job_class.job_logger
      logger2 = test_job_class.job_logger
      expect(logger1).to eq(logger2)
    end

    it "uses custom JobLogFormatter" do
      formatter = test_job_class.job_logger.formatter
      expect(formatter).to be_a(JobLoggable::JobLogFormatter)
    end
  end

  describe ".job_log_file_path" do
    it "returns correct path for simple job name" do
      expected_path = Rails.root.join("log", "sidekiq", "test_job.log").to_s
      expect(test_job_class.job_log_file_path).to eq(expected_path)
    end

    it "returns correct path for namespaced job" do
      expected_path = Rails.root.join("log", "sidekiq", "strategies", "test_job.log").to_s
      expect(namespaced_job_class.job_log_file_path).to eq(expected_path)
    end
  end

  describe ".job_display_name" do
    it "returns demodulized job name" do
      expect(test_job_class.job_display_name).to eq("TestJob")
    end

    it "returns demodulized name for namespaced job" do
      expect(namespaced_job_class.job_display_name).to eq("TestJob")
    end
  end

  describe "#job_logger" do
    let(:job_instance) { test_job_class.new }

    it "delegates to class method" do
      expect(job_instance.job_logger).to eq(test_job_class.job_logger)
    end
  end

  describe JobLoggable::JobLogFormatter do
    let(:formatter) { JobLoggable::JobLogFormatter.new(test_job_class) }
    let(:timestamp) { Time.parse("2026-01-30 13:45:23") }

    it "formats string messages correctly" do
      output = formatter.call("INFO", timestamp, nil, "Test message")
      expect(output).to eq("[2026-01-30 13:45:23] [TestJob] [INFO] Test message\n")
    end

    it "formats hash messages with JID" do
      msg = { jid: "abc123", message: "Starting job", arg1: "value1" }
      output = formatter.call("INFO", timestamp, nil, msg)
      expect(output).to include("[JID:abc123]")
      expect(output).to include("Starting job")
      expect(output).to include("arg1=value1")
    end

    it "formats hash messages without JID" do
      msg = { message: "Processing", count: 42 }
      output = formatter.call("WARN", timestamp, nil, msg)
      expect(output).to include("Processing")
      expect(output).to include("count=42")
      expect(output).not_to include("[JID:")
    end
  end

  describe "helper methods" do
    let(:job_instance) do
      instance = test_job_class.new
      # Mock jid method that Sidekiq provides
      allow(instance).to receive(:jid).and_return("test-jid-123")
      instance
    end

    describe "#log_job_start" do
      it "logs start message with JID" do
        expect(job_instance.job_logger).to receive(:info).with(hash_including(
          message: "Starting job",
          jid: "test-jid-123"
        ))
        job_instance.log_job_start
      end

      it "includes additional arguments" do
        expect(job_instance.job_logger).to receive(:info).with(hash_including(
          message: "Starting job",
          jid: "test-jid-123",
          arg1: "value1"
        ))
        job_instance.log_job_start(arg1: "value1")
      end
    end

    describe "#log_job_end" do
      it "logs completion message" do
        expect(job_instance.job_logger).to receive(:info).with(hash_including(
          message: "Completed job",
          jid: "test-jid-123"
        ))
        job_instance.log_job_end
      end

      it "calculates and includes duration" do
        start_time = Time.now - 5.seconds
        expect(job_instance.job_logger).to receive(:info).with(hash_including(
          duration: /5\.\d+s/
        ))
        job_instance.log_job_end(start_time: start_time)
      end

      it "includes additional data" do
        expect(job_instance.job_logger).to receive(:info).with(hash_including(
          records_processed: 100
        ))
        job_instance.log_job_end(records_processed: 100)
      end
    end

    describe "#log_job_error" do
      let(:error) do
        begin
          raise StandardError, "Test error"
        rescue => e
          e
        end
      end

      it "logs error with message and class" do
        expect(job_instance.job_logger).to receive(:error).with(hash_including(
          message: "Job failed",
          jid: "test-jid-123",
          error: "Test error",
          error_class: "StandardError"
        ))
        job_instance.log_job_error(error)
      end

      it "includes backtrace" do
        expect(job_instance.job_logger).to receive(:error).with(hash_including(
          backtrace: kind_of(String)
        ))
        job_instance.log_job_error(error)
      end

      it "includes additional data" do
        expect(job_instance.job_logger).to receive(:error).with(hash_including(
          record_id: 42
        ))
        job_instance.log_job_error(error, record_id: 42)
      end
    end
  end
end
