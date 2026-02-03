# frozen_string_literal: true

class Admin::LogsController < ApplicationController
  require_admin

  def index
    @active_tab = params[:tab] || "job"
    @logs = collect_logs
  end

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

  def download
    @active_tab = params[:active_tab]
    job_name = params[:id]
    reader = Logs::ReaderService.new(job_name, log_type: @active_tab.to_sym)

    unless reader.exists?
      redirect_to admin_logs_path, alert: "Log file not found"
      return
    end

    log_path = reader.log_file_path
    send_file log_path,
              filename: "#{job_name.gsub('/', '_')}.log",
              type: "text/plain",
              disposition: "attachment"
  end

  private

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
