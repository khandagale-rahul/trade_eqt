# frozen_string_literal: true

require "rails_helper"

RSpec.describe SidekiqLogs::RotationService do
  let(:log_dir) { Rails.root.join("log", "sidekiq", "test") }
  let(:log_file) { log_dir.join("test_job.log") }

  before do
    FileUtils.mkdir_p(log_dir)
  end

  after do
    FileUtils.rm_rf(log_dir)
  end

  describe ".rotate_all" do
    it "rotates all log files in sidekiq directory" do
      # Create test log files
      FileUtils.touch(log_file)
      File.write(log_file, "test\n" * 60_000) # Exceed threshold

      expect { described_class.rotate_all }.not_to raise_error
    end
  end

  describe ".rotate" do
    context "when file does not exist" do
      it "does nothing" do
        expect { described_class.rotate("nonexistent.log") }.not_to raise_error
      end
    end

    context "with line_count strategy" do
      before do
        allow(Rails.application.config.x.sidekiq_logs).to receive(:rotation_strategy).and_return(:line_count)
        allow(Rails.application.config.x.sidekiq_logs).to receive(:rotation_threshold).and_return(100)
        allow(Rails.application.config.x.sidekiq_logs).to receive(:keep_rotated).and_return(3)
      end

      it "rotates file when line count exceeds threshold" do
        File.write(log_file, "line\n" * 150)

        described_class.rotate(log_file.to_s)

        expect(File.exist?("#{log_file}.1")).to be true
        expect(File.size(log_file)).to eq(0)
      end

      it "does not rotate when below threshold" do
        File.write(log_file, "line\n" * 50)

        described_class.rotate(log_file.to_s)

        expect(File.exist?("#{log_file}.1")).to be false
      end

      it "keeps only specified number of rotated files" do
        File.write(log_file, "line\n" * 150)

        # Create existing rotated files
        FileUtils.touch("#{log_file}.1")
        FileUtils.touch("#{log_file}.2")

        described_class.rotate(log_file.to_s)

        expect(File.exist?("#{log_file}.1")).to be true
        expect(File.exist?("#{log_file}.2")).to be true
        expect(File.exist?("#{log_file}.3")).to be true
      end
    end

    context "with daily strategy" do
      before do
        allow(Rails.application.config.x.sidekiq_logs).to receive(:rotation_strategy).and_return(:daily)
        allow(Rails.application.config.x.sidekiq_logs).to receive(:compress).and_return(false)
      end

      it "creates timestamped log file" do
        File.write(log_file, "test content")

        described_class.rotate(log_file.to_s)

        timestamp = Time.now.strftime("%Y%m%d")
        rotated_file = "#{log_file}.#{timestamp}"

        expect(File.exist?(rotated_file)).to be true
      end

      it "truncates original log file" do
        File.write(log_file, "test content")

        described_class.rotate(log_file.to_s)

        expect(File.size(log_file)).to eq(0)
      end

      it "does not rotate if already rotated today" do
        File.write(log_file, "test content")

        # Create today's rotated file
        timestamp = Time.now.strftime("%Y%m%d")
        rotated_file = "#{log_file}.#{timestamp}"
        FileUtils.touch(rotated_file)

        original_size = File.size(log_file)
        described_class.rotate(log_file.to_s)

        # Original file should not be truncated
        expect(File.size(log_file)).to eq(original_size)
      end

      context "with compression enabled" do
        before do
          allow(Rails.application.config.x.sidekiq_logs).to receive(:compress).and_return(true)
        end

        it "compresses rotated file" do
          File.write(log_file, "test content\n" * 100)

          described_class.rotate(log_file.to_s)

          timestamp = Time.now.strftime("%Y%m%d")
          compressed_file = "#{log_file}.#{timestamp}.gz"

          expect(File.exist?(compressed_file)).to be true
        end

        it "deletes uncompressed file after compression" do
          File.write(log_file, "test content")

          described_class.rotate(log_file.to_s)

          timestamp = Time.now.strftime("%Y%m%d")
          rotated_file = "#{log_file}.#{timestamp}"

          expect(File.exist?(rotated_file)).to be false
        end
      end
    end
  end

  describe ".cleanup_old_logs" do
    before do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
      allow(Rails.application.config.x.sidekiq_logs).to receive(:retention_days).and_return(30)
    end

    it "deletes compressed files older than retention period" do
      old_file = log_dir.join("old_job.log.20250101.gz")
      FileUtils.touch(old_file)
      old_time = 35.days.ago.to_time
      File.utime(old_time, old_time, old_file)

      described_class.cleanup_old_logs

      expect(File.exist?(old_file)).to be false
    end

    it "keeps files within retention period" do
      recent_file = log_dir.join("recent_job.log.#{Time.now.strftime('%Y%m%d')}.gz")
      FileUtils.touch(recent_file)

      described_class.cleanup_old_logs

      expect(File.exist?(recent_file)).to be true
    end

    it "does nothing in non-production environments" do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("development"))

      old_file = log_dir.join("old_job.log.20250101.gz")
      FileUtils.touch(old_file)
      old_time = 35.days.ago.to_time
      File.utime(old_time, old_time, old_file)

      described_class.cleanup_old_logs

      expect(File.exist?(old_file)).to be true
    end
  end
end
