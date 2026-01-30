# frozen_string_literal: true

module Admin
  class JobLogsController < ApplicationController
    require_admin

    before_action :validate_job_name, only: %i[show download tail]

    # List all job logs
    def index
      @job_logs = collect_job_logs
    end

    # Show specific job log
    def show
      @job_name = params[:id]
      @reader = SidekiqLogs::ReaderService.new(@job_name)

      unless @reader.exists?
        redirect_to admin_job_logs_path, alert: "Log file not found for job: #{@job_name}"
        return
      end

      @metadata = @reader.metadata
      @lines = params[:lines]&.to_i || 1000
      @level_filter = params[:level]
      @search_query = params[:search]

      @log_content = if @search_query.present?
                       @reader.search(@search_query, max_results: @lines)
      elsif @level_filter.present?
                       @reader.filter_by_level(@level_filter, max_results: @lines)
      else
                       @reader.tail(lines: @lines)
      end

      @level_stats = @reader.level_stats
    end

    # Download log file
    def download
      job_name = params[:id]
      reader = SidekiqLogs::ReaderService.new(job_name)

      unless reader.exists?
        redirect_to admin_job_logs_path, alert: "Log file not found"
        return
      end

      # Security: Ensure the path is within the log directory
      log_path = reader.log_file_path
      unless log_path.to_s.start_with?(Rails.root.join("log", "sidekiq").to_s)
        redirect_to admin_job_logs_path, alert: "Invalid log file path"
        return
      end

      send_file log_path,
                filename: "#{job_name.gsub('/', '_')}.log",
                type: "text/plain",
                disposition: "attachment"
    end

    # AJAX endpoint for real-time log updates
    def tail
      job_name = params[:id]
      reader = SidekiqLogs::ReaderService.new(job_name)

      unless reader.exists?
        render json: { error: "Log file not found" }, status: :not_found
        return
      end

      lines = params[:lines]&.to_i || 100
      content = reader.tail(lines: lines)

      render json: {
        success: true,
        content: content,
        metadata: reader.metadata
      }
    end

    private

    # Validate job_name to prevent path traversal attacks
    def validate_job_name
      job_name = params[:id]

      # Reject if contains path traversal sequences or invalid characters
      if job_name.blank? || job_name.include?("..") || job_name.start_with?("/") || job_name.include?("\0")
        redirect_to admin_job_logs_path, alert: "Invalid job name"
        return false
      end

      # Only allow alphanumeric, hyphens, underscores, and forward slashes
      unless job_name.match?(/\A[a-zA-Z0-9_\-\/]+\z/)
        redirect_to admin_job_logs_path, alert: "Invalid characters in job name"
        return false
      end

      # Ensure the constructed path is within the sidekiq log directory
      reader = SidekiqLogs::ReaderService.new(job_name)
      log_path = reader.log_file_path
      sidekiq_log_dir = Rails.root.join("log", "sidekiq")

      # Resolve both paths if they exist, otherwise check string prefix
      begin
        resolved_log_path = log_path.realpath.to_s if log_path.exist?
        resolved_sidekiq_dir = sidekiq_log_dir.realpath.to_s

        if resolved_log_path && !resolved_log_path.start_with?(resolved_sidekiq_dir)
          redirect_to admin_job_logs_path, alert: "Invalid log file path"
          return false
        end
      rescue StandardError
        # If realpath fails, check that the constructed path is within the directory
        unless log_path.to_s.start_with?(sidekiq_log_dir.to_s)
          redirect_to admin_job_logs_path, alert: "Invalid log file path"
          return false
        end
      end

      true
    rescue StandardError => e
      Rails.logger.error "Job name validation error: #{e.message}"
      redirect_to admin_job_logs_path, alert: "Invalid job name"
      false
    end

    def collect_job_logs
      log_files = Dir.glob(Rails.root.join("log", "sidekiq", "**", "*.log"))
                     .sort

      log_files.map do |log_file|
        relative_path = Pathname.new(log_file)
                               .relative_path_from(Rails.root.join("log", "sidekiq"))
                               .to_s
                               .sub(/\.log$/, "")

        reader = SidekiqLogs::ReaderService.new(relative_path)

        {
          name: relative_path,
          display_name: relative_path.split("/").last.titleize,
          namespace: relative_path.include?("/") ? relative_path.split("/")[0..-2].join("/").titleize : nil,
          metadata: reader.metadata,
          level_stats: reader.level_stats
        }
      end
    end
  end
end
