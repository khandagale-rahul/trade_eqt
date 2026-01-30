# frozen_string_literal: true

namespace :sidekiq_logs do
  desc "Rotate all Sidekiq job log files"
  task rotate: :environment do
    puts "Rotating Sidekiq job logs..."
    SidekiqLogs::RotationService.rotate_all
    puts "Log rotation completed."
  end

  desc "List all Sidekiq job log files with metadata"
  task list: :environment do
    log_files = Dir.glob(Rails.root.join("log", "sidekiq", "**", "*.log"))
                   .sort

    if log_files.empty?
      puts "No log files found."
      return
    end

    puts "\nSidekiq Job Log Files:"
    puts "-" * 100

    log_files.each do |log_file|
      stat = File.stat(log_file)
      size_mb = (stat.size / 1024.0 / 1024.0).round(2)
      modified = stat.mtime.strftime("%Y-%m-%d %H:%M:%S")
      line_count = `wc -l < #{log_file}`.strip

      # Get relative path from log/sidekiq
      relative_path = Pathname.new(log_file).relative_path_from(Rails.root.join("log", "sidekiq"))

      printf "%-50s | %8s MB | %10s lines | Modified: %s\n",
             relative_path.to_s,
             size_mb,
             line_count,
             modified
    end

    puts "-" * 100
  end

  desc "Show last N lines of a job log file (usage: rake sidekiq_logs:tail[job_name,100])"
  task :tail, [ :job_name, :lines ] => :environment do |_t, args|
    args.with_defaults(lines: "100")

    if args[:job_name].blank?
      puts "Error: Please provide a job name."
      puts "Usage: rake sidekiq_logs:tail[daily_instrument_detail_import_job,100]"
      puts "       rake sidekiq_logs:tail[strategies/scan_entry_rule_job,50]"
      next
    end

    log_file = Rails.root.join("log", "sidekiq", "#{args[:job_name]}.log")

    unless File.exist?(log_file)
      puts "Error: Log file not found: #{log_file}"
      next
    end

    puts "Last #{args[:lines]} lines of #{args[:job_name]}:"
    puts "-" * 100

    system("tail", "-n", args[:lines], log_file.to_s)

    puts "-" * 100
  end

  desc "Remove old compressed log files (production only)"
  task cleanup: :environment do
    unless Rails.env.production?
      puts "Cleanup is only needed in production environment."
      return
    end

    puts "Cleaning up old compressed log files..."
    SidekiqLogs::RotationService.cleanup_old_logs
    puts "Cleanup completed."
  end

  desc "Show statistics for all job logs"
  task stats: :environment do
    log_files = Dir.glob(Rails.root.join("log", "sidekiq", "**", "*.log"))

    total_size = 0
    total_lines = 0

    puts "\nJob Log Statistics:"
    puts "-" * 100

    log_files.each do |log_file|
      stat = File.stat(log_file)
      size = stat.size
      total_size += size

      line_count = `wc -l < #{log_file}`.strip.to_i
      total_lines += line_count

      relative_path = Pathname.new(log_file).relative_path_from(Rails.root.join("log", "sidekiq"))

      printf "%-50s | %8.2f MB | %10d lines\n",
             relative_path.to_s,
             size / 1024.0 / 1024.0,
             line_count
    end

    puts "-" * 100
    printf "%-50s | %8.2f MB | %10d lines\n",
           "TOTAL",
           total_size / 1024.0 / 1024.0,
           total_lines
    puts "-" * 100
  end
end
