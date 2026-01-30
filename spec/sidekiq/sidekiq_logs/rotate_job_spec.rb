# frozen_string_literal: true

require "rails_helper"

RSpec.describe SidekiqLogs::RotateJob, type: :job do
  describe "#perform" do
    it "calls RotationService.rotate_all" do
      expect(SidekiqLogs::RotationService).to receive(:rotate_all)
      described_class.new.perform
    end

    it "logs job execution" do
      allow(SidekiqLogs::RotationService).to receive(:rotate_all)

      job = described_class.new
      allow(job).to receive(:jid).and_return("test-jid")

      expect(job.job_logger).to receive(:info).with(hash_including(message: "Starting log rotation for all Sidekiq jobs"))
      expect(job.job_logger).to receive(:info).with(hash_including(message: "Starting job"))
      expect(job.job_logger).to receive(:info).with(hash_including(message: "Completed job"))

      job.perform
    end

    it "logs errors when rotation fails" do
      allow(SidekiqLogs::RotationService).to receive(:rotate_all).and_raise(StandardError, "Rotation failed")

      job = described_class.new
      allow(job).to receive(:jid).and_return("test-jid")

      expect(job.job_logger).to receive(:error).with(hash_including(message: "Job failed"))
      expect { job.perform }.to raise_error(StandardError)
    end
  end
end
