# frozen_string_literal: true

module Logs
  class RotationService
    class << self
      def rotate_all
        log_files = Dir.glob(Rails.root.join("log", "sidekiq", "**", "*.log"))
        log_files += Dir.glob(Rails.root.join("log", "services", "*.log"))

        # Also rotate main Rails environment logs (production.log, etc.)
        log_files += Dir.glob(Rails.root.join("log", "*.log")).reject { |f| f.end_with?("test.log", "development.log") }

        log_files.each do |log_file|
          rotate(log_file)
        end
      end

      # Rotate a specific log file
      def rotate(log_file_path)
        return unless File.exist?(log_file_path)

        strategy = Rails.application.config.x.sidekiq_logs&.rotation_strategy || :line_count

        case strategy
        when :line_count
          rotate_by_line_count(log_file_path)
        when :daily
          rotate_daily(log_file_path)
        end
      end

      # Clean up old compressed log files (production only)
      def cleanup_old_logs
        return unless Rails.env.production?

        retention_days = Rails.application.config.x.sidekiq_logs&.retention_days || 30
        cutoff_time = retention_days.days.ago

        # Clean up all rotated/compressed logs
        compressed_files = Dir.glob(Rails.root.join("log", "sidekiq", "**", "*.log.*.gz"))
        compressed_files += Dir.glob(Rails.root.join("log", "services", "*.log.*.gz"))
        compressed_files += Dir.glob(Rails.root.join("log", "*.log.*.gz"))

        compressed_files.each do |file|
          if File.mtime(file) < cutoff_time
            File.delete(file)
            Rails.logger.info "Deleted old log file: #{file}"
          end
        end
      end

      private

      # Rotate based on line count (development)
      def rotate_by_line_count(log_file_path)
        threshold = Rails.application.config.x.sidekiq_logs&.rotation_threshold || 50_000
        keep_rotated = Rails.application.config.x.sidekiq_logs&.keep_rotated || 3

        line_count = count_lines(log_file_path)
        return if line_count < threshold

        # Shift existing rotated files
        (keep_rotated - 1).downto(1) do |i|
          old_file = "#{log_file_path}.#{i}"
          new_file = "#{log_file_path}.#{i + 1}"

          if File.exist?(old_file)
            if i + 1 > keep_rotated
              File.delete(old_file) # Delete oldest file
            else
              File.rename(old_file, new_file)
            end
          end
        end

        # Move current log to .1
        File.rename(log_file_path, "#{log_file_path}.1")

        # Create new empty log file
        FileUtils.touch(log_file_path)

        Rails.logger.info "Rotated log file (line count): #{log_file_path} (#{line_count} lines)"
      end

      # Rotate daily with compression (production)
      def rotate_daily(log_file_path)
        return if rotated_today?(log_file_path)

        timestamp = Time.zone.now.strftime("%Y%m%d")
        rotated_file = "#{log_file_path}.#{timestamp}"

        # Copy current log to timestamped file
        FileUtils.cp(log_file_path, rotated_file)

        # Truncate current log
        File.truncate(log_file_path, 0)

        # Compress rotated file if configured
        if Rails.application.config.x.sidekiq_logs&.compress
          compress_file(rotated_file)
        end

        Rails.logger.info "Rotated log file (daily): #{log_file_path}"
      end

      # Check if log was already rotated today
      def rotated_today?(log_file_path)
        timestamp = Time.zone.now.strftime("%Y%m%d")
        rotated_file = "#{log_file_path}.#{timestamp}"

        File.exist?(rotated_file) || File.exist?("#{rotated_file}.gz")
      end

      # Compress a file using gzip
      def compress_file(file_path)
        compressed_path = "#{file_path}.gz"

        Zlib::GzipWriter.open(compressed_path) do |gz|
          File.open(file_path, "rb") do |file|
            while (chunk = file.read(8192))
              gz.write(chunk)
            end
          end
        end

        # Delete uncompressed file after successful compression
        File.delete(file_path)

        Rails.logger.info "Compressed log file: #{compressed_path}"
      end

      # Count lines in a file efficiently
      def count_lines(file_path)
        count = 0
        File.foreach(file_path) { count += 1 }
        count
      rescue StandardError => e
        Rails.logger.error "Error counting lines in #{file_path}: #{e.message}"
        0
      end
    end
  end
end
