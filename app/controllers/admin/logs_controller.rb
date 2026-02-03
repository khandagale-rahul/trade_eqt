# frozen_string_literal: true

class Admin::LogsController < ApplicationController
  require_admin

  # before_action :validate_job_name, only: %i[show download tail]
  # before_action :validate_service_name, only: %i[service_log download_service_log tail_service_log]

  # List all job logs (default tab)
  def index
    @active_tab = params[:tab] || "job"
    @logs = collect_logs
  end

  # Show specific job log
  def show
    @active_tab = params[:active_tab]
    @job_name = params[:id]
    @reader = Logs::ReaderService.new(@job_name, log_type: @active_tab.to_sym)

    unless @reader.exists?
      redirect_to admin_logs_path, alert: "Log file not found for job: #{@job_name}"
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
    reader = Logs::ReaderService.new(job_name, log_type: :job)

    unless reader.exists?
      redirect_to admin_logs_path, alert: "Log file not found"
      return
    end

    # Security: Ensure the path is within the log directory
    log_path = reader.log_file_path
    unless log_path.to_s.start_with?(Logs::ReaderService.log_dir_for(:job).to_s)
      redirect_to admin_logs_path, alert: "Invalid log file path"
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
    reader = Logs::ReaderService.new(job_name, log_type: :job)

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

  # # AJAX endpoint to list service logs
  # def service_logs
  #   service_logs = collect_service_logs

  #   render json: {
  #     success: true,
  #     service_logs: service_logs
  #   }
  # end

  # # Show specific service log
  # def service_log
  #   @service_name = params[:name]
  #   @reader = Logs::ReaderService.new(@service_name, log_type: :service)

  #   unless @reader.exists?
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Log file not found for service: #{@service_name}"
  #     return
  #   end

  #   @metadata = @reader.metadata
  #   @lines = params[:lines]&.to_i || 1000
  #   @level_filter = params[:level]
  #   @search_query = params[:search]

  #   @log_content = if @search_query.present?
  #                     @reader.search(@search_query, max_results: @lines)
  #   elsif @level_filter.present?
  #                     @reader.filter_by_level(@level_filter, max_results: @lines)
  #   else
  #                     @reader.tail(lines: @lines)
  #   end

  #   @level_stats = @reader.level_stats

  #   render :show_service_log
  # end

  # # Download service log file
  # def download_service_log
  #   service_name = params[:name]
  #   reader = Logs::ReaderService.new(service_name, log_type: :service)

  #   unless reader.exists?
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Log file not found"
  #     return
  #   end

  #   # Security: Ensure the path is within the log directory
  #   log_path = reader.log_file_path
  #   unless log_path.to_s.start_with?(Logs::ReaderService.log_dir_for(:service).to_s)
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid log file path"
  #     return
  #   end

  #   send_file log_path,
  #             filename: "#{service_name.gsub('/', '_')}.log",
  #             type: "text/plain",
  #             disposition: "attachment"
  # end

  # # AJAX endpoint for real-time service log updates
  # def tail_service_log
  #   service_name = params[:name]
  #   reader = Logs::ReaderService.new(service_name, log_type: :service)

  #   unless reader.exists?
  #     render json: { error: "Log file not found" }, status: :not_found
  #     return
  #   end

  #   lines = params[:lines]&.to_i || 100
  #   content = reader.tail(lines: lines)

  #   render json: {
  #     success: true,
  #     content: content,
  #     metadata: reader.metadata
  #   }
  # end

  private

  # Validate job_name to prevent path traversal attacks
  # def validate_job_name
  #   job_name = params[:id]

  #   # Reject if contains path traversal sequences or invalid characters
  #   if job_name.blank? || job_name.include?("..") || job_name.start_with?("/") || job_name.include?("\0")
  #     redirect_to admin_logs_path, alert: "Invalid job name"
  #     return false
  #   end

  #   # Only allow alphanumeric, hyphens, underscores, and forward slashes
  #   unless job_name.match?(/\A[a-zA-Z0-9_\-\/]+\z/)
  #     redirect_to admin_logs_path, alert: "Invalid characters in job name"
  #     return false
  #   end

  #   # Ensure the constructed path is within the sidekiq log directory
  #   reader = Logs::ReaderService.new(job_name, log_type: :job)
  #   log_path = reader.log_file_path
  #   sidekiq_log_dir = Logs::ReaderService.log_dir_for(:job)

  #   # Resolve both paths if they exist, otherwise check string prefix
  #   begin
  #     resolved_log_path = log_path.realpath.to_s if log_path.exist?
  #     resolved_sidekiq_dir = sidekiq_log_dir.realpath.to_s

  #     if resolved_log_path && !resolved_log_path.start_with?(resolved_sidekiq_dir)
  #       redirect_to admin_logs_path, alert: "Invalid log file path"
  #       return false
  #     end
  #   rescue StandardError
  #     # If realpath fails, check that the constructed path is within the directory
  #     unless log_path.to_s.start_with?(sidekiq_log_dir.to_s)
  #       redirect_to admin_logs_path, alert: "Invalid log fie_service_name
  #   service_name = params[:name]

  #   # Reject if contains path traversal sequences or invalid characters
  #   if service_name.blank? || service_name.include?("..") || service_name.start_with?("/") || service_name.include?("\0")
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid service name"
  #     return false
  #   end

  #   # Only allow alphanumeric, hyphens, underscores, and forward slashes
  #   unless service_name.match?(/\A[a-zA-Z0-9_\-\/]+\z/)
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid characters in service name"
  #     return false
  #   end

  #   # Ensure the constructed path is within the services log directory
  #   reader = Logs::ReaderService.new(service_name, log_type: :service)
  #   log_path = reader.log_file_path
  #   services_log_dir = Logs::ReaderService.log_dir_for(:service)

  #   # Resolve both paths if they exist, otherwise check string prefix
  #   begin
  #     resolved_log_path = log_path.realpath.to_s if log_path.exist?
  #     resolved_services_dir = services_log_dir.realpath.to_s

  #     if resolved_log_path && !resolved_log_path.start_with?(resolved_services_dir)
  #       redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid log file path"
  #       return false
  #     end
  #   rescue StandardError
  #     # If realpath fails, check that the constructed path is within the directory
  #     unless log_path.to_s.start_with?(services_log_dir.to_s)
  #       redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid log file path"
  #       return false
  #     end
  #   end

  #   true
  # rescue StandardError => e
  #   Rails.logger.error "Service name validation error: #{e.message}"
  #   redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid service name"
  #   false
  # endle path"
  #       return false
  #     end
  #   end

  #   true
  # rescue StandardError => e
  #   Rails.logger.error "Job name validation error: #{e.message}"
  #   redirect_to admin_logs_path, alert: "Invalid job name"
  #   false
  # end

  # Validate service_name to prevent path traversal attacks
  # def validate_service_name
  #   service_name = params[:name]

  #   # Reject if contains path traversal sequences or invalid characters
  #   if service_name.blank? || service_name.include?("..") || service_name.start_with?("/") || service_name.include?("\0")
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid service name"
  #     return false
  #   end

  #   # Only allow alphanumeric, hyphens, underscores, and forward slashes
  #   unless service_name.match?(/\A[a-zA-Z0-9_\-\/]+\z/)
  #     redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid characters in service name"
  #     return false
  #   end

  #   # Ensure the constructed path is within the services log directory
  #   reader = Logs::ReaderService.new(service_name, log_type: :service)
  #   log_path = reader.log_file_path
  #   services_log_dir = Logs::ReaderService.log_dir_for(:service)

  #   # Resolve both paths if they exist, otherwise check string prefix
  #   begin
  #     resolved_log_path = log_path.realpath.to_s if log_path.exist?
  #     resolved_services_dir = services_log_dir.realpath.to_s

  #     if resolved_log_path && !resolved_log_path.start_with?(resolved_services_dir)
  #       redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid log file path"
  #       return false
  #     end
  #   rescue StandardError
  #     # If realpath fails, check that the constructed path is within the directory
  #     unless log_path.to_s.start_with?(services_log_dir.to_s)
  #       redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid log file path"
  #       return false
  #     end
  #   end

  #   true
  # rescue StandardError => e
  #   Rails.logger.error "Service name validation error: #{e.message}"
  #   redirect_to admin_logs_path(tab: "service_logs"), alert: "Invalid service name"
  #   false
  # end

  def collect_logs
    if @active_tab == "job"
      collect_job_logs
    elsif @active_tab == "service"
      collect_service_logs
    end
  end

  def collect_job_logs
    Logs::ReaderService.all_job_logs
  end

  def collect_service_logs
    Logs::ReaderService.all_service_logs
  end
end
