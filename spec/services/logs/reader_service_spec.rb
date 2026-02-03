# frozen_string_literal: true

require "rails_helper"

RSpec.describe Logs::ReaderService do
  describe "job logs" do
    let(:job_name) { "test/test_job" }
    let(:log_dir) { Rails.root.join("log", "sidekiq", "test") }
    let(:log_file) { log_dir.join("test_job.log") }
    let(:reader) { described_class.new(job_name, log_type: :job) }

    before do
      FileUtils.mkdir_p(log_dir)
    end

    after do
      FileUtils.rm_rf(log_dir)
    end

    describe "#initialize" do
      it "sets the correct log_type" do
        expect(reader.log_type).to eq(:job)
      end

      it "sets the correct log_file_path" do
        expect(reader.log_file_path).to eq(log_file)
      end

      it "raises ArgumentError for invalid log_type" do
        expect { described_class.new("test", log_type: :invalid) }.to raise_error(ArgumentError, /Invalid log_type/)
      end
    end

    describe "#exists?" do
      it "returns true when log file exists" do
        FileUtils.touch(log_file)
        expect(reader.exists?).to be true
      end

      it "returns false when log file does not exist" do
        expect(reader.exists?).to be false
      end
    end

    describe "#tail" do
      it "returns last N lines from log file" do
        File.write(log_file, (1..100).map { |i| "Line #{i}" }.join("\n"))

        lines = reader.tail(lines: 10)

        expect(lines.size).to eq(10)
        expect(lines.last).to include("Line 100")
      end

      it "returns all lines if file has fewer lines than requested" do
        File.write(log_file, "Line 1\nLine 2\nLine 3")

        lines = reader.tail(lines: 100)

        expect(lines.size).to eq(3)
      end

      it "returns empty array if file does not exist" do
        lines = reader.tail(lines: 10)
        expect(lines).to eq([])
      end
    end

    describe "#metadata" do
      context "when file exists" do
        before do
          File.write(log_file, "test\n" * 100)
        end

        it "returns file metadata" do
          metadata = reader.metadata

          expect(metadata[:exists]).to be true
          expect(metadata[:size]).to be > 0
          expect(metadata[:size_mb]).to be >= 0
          expect(metadata[:modified_at]).to be_a(Time)
          expect(metadata[:line_count]).to eq(100)
          expect(metadata[:readable]).to be true
        end
      end

      context "when file does not exist" do
        it "returns default metadata" do
          metadata = reader.metadata

          expect(metadata[:exists]).to be false
          expect(metadata[:size]).to eq(0)
          expect(metadata[:size_mb]).to eq(0.0)
          expect(metadata[:modified_at]).to be_nil
          expect(metadata[:line_count]).to eq(0)
          expect(metadata[:readable]).to be false
        end
      end
    end

    describe "#search" do
      before do
        log_content = <<~LOG
          [2026-01-30 10:00:00] [TestJob] [INFO] Starting job
          [2026-01-30 10:00:05] [TestJob] [ERROR] Error occurred
          [2026-01-30 10:00:10] [TestJob] [INFO] Processing records
          [2026-01-30 10:00:15] [TestJob] [ERROR] Another error
          [2026-01-30 10:00:20] [TestJob] [INFO] Completed job
        LOG
        File.write(log_file, log_content)
      end

      it "finds lines matching query" do
        results = reader.search("ERROR")
        expect(results.size).to eq(2)
        expect(results.first).to include("Error occurred")
      end

      it "returns empty array for non-matching query" do
        results = reader.search("NOTFOUND")
        expect(results).to be_empty
      end

      it "respects max_results limit" do
        results = reader.search("INFO", max_results: 2)
        expect(results.size).to eq(2)
      end

      it "returns empty array if file does not exist" do
        FileUtils.rm(log_file)
        results = reader.search("ERROR")
        expect(results).to eq([])
      end
    end

    describe "#filter_by_level" do
      before do
        log_content = <<~LOG
          [2026-01-30 10:00:00] [TestJob] [INFO] Starting
          [2026-01-30 10:00:05] [TestJob] [ERROR] Error 1
          [2026-01-30 10:00:10] [TestJob] [WARN] Warning
          [2026-01-30 10:00:15] [TestJob] [ERROR] Error 2
          [2026-01-30 10:00:20] [TestJob] [INFO] Completed
        LOG
        File.write(log_file, log_content)
      end

      it "filters lines by ERROR level" do
        results = reader.filter_by_level("ERROR")
        expect(results.size).to eq(2)
        expect(results.all? { |l| l.include?("[ERROR]") }).to be true
      end

      it "filters lines by INFO level" do
        results = reader.filter_by_level("INFO")
        expect(results.size).to eq(2)
        expect(results.all? { |l| l.include?("[INFO]") }).to be true
      end

      it "filters lines by WARN level" do
        results = reader.filter_by_level("WARN")
        expect(results.size).to eq(1)
        expect(results.first).to include("Warning")
      end

      it "respects max_results limit" do
        results = reader.filter_by_level("INFO", max_results: 1)
        expect(results.size).to eq(1)
      end
    end

    describe "#level_stats" do
      before do
        log_content = <<~LOG
          [2026-01-30 10:00:00] [TestJob] [INFO] Info 1
          [2026-01-30 10:00:05] [TestJob] [ERROR] Error 1
          [2026-01-30 10:00:10] [TestJob] [WARN] Warning
          [2026-01-30 10:00:15] [TestJob] [ERROR] Error 2
          [2026-01-30 10:00:20] [TestJob] [INFO] Info 2
          [2026-01-30 10:00:25] [TestJob] [INFO] Info 3
        LOG
        File.write(log_file, log_content)
      end

      it "returns count of each log level" do
        stats = reader.level_stats

        expect(stats["INFO"]).to eq(3)
        expect(stats["ERROR"]).to eq(2)
        expect(stats["WARN"]).to eq(1)
        expect(stats["DEBUG"]).to eq(0)
      end

      it "returns empty hash if file does not exist" do
        FileUtils.rm(log_file)
        stats = reader.level_stats
        expect(stats).to eq({})
      end
    end

    describe "#read_all" do
      it "reads entire file content" do
        content = "Test content\nLine 2"
        File.write(log_file, content)

        result = reader.read_all
        expect(result).to eq(content)
      end

      it "returns empty string if file does not exist" do
        result = reader.read_all
        expect(result).to eq("")
      end
    end

    describe "#read_range" do
      before do
        File.write(log_file, (1..10).map { |i| "Line #{i}" }.join("\n"))
      end

      it "reads specific line range" do
        lines = reader.read_range(start_line: 3, end_line: 5)

        expect(lines.size).to eq(3)
        expect(lines.first).to eq("Line 3")
        expect(lines.last).to eq("Line 5")
      end

      it "handles range exceeding file size" do
        lines = reader.read_range(start_line: 8, end_line: 20)

        expect(lines.size).to eq(3) # Lines 8, 9, 10
      end

      it "returns empty array if file does not exist" do
        FileUtils.rm(log_file)
        lines = reader.read_range(start_line: 1, end_line: 10)
        expect(lines).to eq([])
      end
    end
  end

  describe "service logs" do
    let(:service_name) { "test_service" }
    let(:log_dir) { Rails.root.join("log", "services") }
    let(:log_file) { log_dir.join("test_service.log") }
    let(:reader) { described_class.new(service_name, log_type: :service) }

    before do
      FileUtils.mkdir_p(log_dir)
    end

    after do
      FileUtils.rm_f(log_file)
    end

    describe "#initialize" do
      it "sets the correct log_type" do
        expect(reader.log_type).to eq(:service)
      end

      it "sets the correct log_file_path" do
        expect(reader.log_file_path).to eq(log_file)
      end
    end

    describe "#exists?" do
      it "returns true when log file exists" do
        FileUtils.touch(log_file)
        expect(reader.exists?).to be true
      end

      it "returns false when log file does not exist" do
        expect(reader.exists?).to be false
      end
    end

    describe "#tail" do
      it "returns last N lines from log file" do
        File.write(log_file, (1..50).map { |i| "Service Line #{i}" }.join("\n"))

        lines = reader.tail(lines: 5)

        expect(lines.size).to eq(5)
        expect(lines.last).to include("Service Line 50")
      end
    end
  end

  describe "class methods" do
    describe ".all_logs" do
      let(:job_log_dir) { Rails.root.join("log", "sidekiq", "test_class_methods") }
      let(:service_log_dir) { Rails.root.join("log", "services") }

      before do
        FileUtils.mkdir_p(job_log_dir)
        FileUtils.mkdir_p(service_log_dir)
        File.write(job_log_dir.join("test_job.log"), "[INFO] test job content")
        File.write(service_log_dir.join("test_service_class.log"), "[INFO] test service content")
      end

      after do
        FileUtils.rm_rf(job_log_dir)
        FileUtils.rm_f(service_log_dir.join("test_service_class.log"))
      end

      it "returns array of job log info" do
        logs = described_class.all_logs(:job)

        expect(logs).to be_an(Array)
        test_log = logs.find { |l| l[:name] == "test_class_methods/test_job" }
        expect(test_log).to be_present
        expect(test_log[:display_name]).to eq("Test Job")
        expect(test_log[:namespace]).to eq("Test Class Methods")
        expect(test_log[:metadata]).to be_present
        expect(test_log[:level_stats]).to be_a(Hash)
      end

      it "returns array of service log info" do
        logs = described_class.all_logs(:service)

        expect(logs).to be_an(Array)
        test_log = logs.find { |l| l[:name] == "test_service_class" }
        expect(test_log).to be_present
        expect(test_log[:display_name]).to eq("Test Service Class")
        expect(test_log[:metadata]).to be_present
      end

      it "raises ArgumentError for invalid log_type" do
        expect { described_class.all_logs(:invalid) }.to raise_error(ArgumentError, /Invalid log_type/)
      end
    end

    describe ".all_job_logs" do
      it "is an alias for all_logs(:job)" do
        expect(described_class).to receive(:all_logs).with(:job).and_return([])
        described_class.all_job_logs
      end
    end

    describe ".all_service_logs" do
      it "is an alias for all_logs(:service)" do
        expect(described_class).to receive(:all_logs).with(:service).and_return([])
        described_class.all_service_logs
      end
    end

    describe ".log_dir_for" do
      it "returns job log directory for :job" do
        expect(described_class.log_dir_for(:job)).to eq(Rails.root.join("log", "sidekiq"))
      end

      it "returns service log directory for :service" do
        expect(described_class.log_dir_for(:service)).to eq(Rails.root.join("log", "services"))
      end

      it "raises KeyError for invalid log_type" do
        expect { described_class.log_dir_for(:invalid) }.to raise_error(KeyError)
      end
    end
  end
end
