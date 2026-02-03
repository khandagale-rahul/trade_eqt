# frozen_string_literal: true

module Logs
  # Common service for reading and analyzing log files (both job logs and service logs)
  class ReaderService
    attr_reader :log_file_path, :log_type

    LOG_DIRECTORIES = {
      job: Rails.root.join("log", "sidekiq"),
      service: Rails.root.join("log", "services")
    }.freeze

    def initialize(name, log_type:)
      @name = name
      @log_type = log_type
      @log_dir = LOG_DIRECTORIES.fetch(log_type) do
        raise ArgumentError, "Invalid log_type: #{log_type}. Must be one of: #{LOG_DIRECTORIES.keys.join(', ')}"
      end
      @log_file_path = @log_dir.join("#{name}.log").expand_path
      unless @log_file_path.to_s.start_with?(@log_dir.to_s + "/")
        raise ArgumentError, "Invalid log name: #{name}"
      end
    end

    # Check if log file exists
    def exists?
      File.exist?(@log_file_path)
    end

    # Read last N lines from the log file efficiently
    def tail(lines: 1000)
      return [] unless exists?

      file_size = File.size(@log_file_path)

      # For small files (< 10MB), read all lines and return last N
      if file_size < 10 * 1024 * 1024
        all_lines = File.readlines(@log_file_path, chomp: true)
        return all_lines.last(lines)
      end

      # For large files, read from end in chunks to avoid loading entire file
      tail_lines_from_large_file(lines)
    rescue StandardError => e
      Rails.logger.error "Error reading log file #{@log_file_path}: #{e.message}"
      []
    end

    # Get metadata about the log file
    def metadata
      return default_metadata unless exists?

      stat = File.stat(@log_file_path)

      {
        exists: true,
        size: stat.size,
        size_mb: (stat.size / 1024.0 / 1024.0).round(2),
        modified_at: stat.mtime,
        line_count: estimate_line_count,
        readable: File.readable?(@log_file_path)
      }
    rescue StandardError => e
      Rails.logger.error "Error reading metadata for #{@log_file_path}: #{e.message}"
      default_metadata.merge(error: e.message)
    end

    # Search for lines matching a query
    def search(query, max_results: 500)
      return [] unless exists?
      return [] if query.blank?

      results = []
      File.foreach(@log_file_path) do |line|
        if line.include?(query)
          results << line.chomp
          break if results.size >= max_results
        end
      end

      results
    rescue StandardError => e
      Rails.logger.error "Error searching log file #{@log_file_path}: #{e.message}"
      []
    end

    # Filter lines by log level
    def filter_by_level(level, max_results: 1000)
      return [] unless exists?

      level_upcase = level.to_s.upcase
      results = []

      File.foreach(@log_file_path) do |line|
        if line.include?("[#{level_upcase}]")
          results << line.chomp
          break if results.size >= max_results
        end
      end

      results
    rescue StandardError => e
      Rails.logger.error "Error filtering log file #{@log_file_path}: #{e.message}"
      []
    end

    # Get log level statistics
    def level_stats
      return {} unless exists?

      stats = Hash.new(0)

      File.foreach(@log_file_path) do |line|
        %w[DEBUG INFO WARN ERROR FATAL].each do |level|
          if line.include?("[#{level}]")
            stats[level] += 1
            break
          end
        end
      end

      stats
    rescue StandardError => e
      Rails.logger.error "Error calculating stats for #{@log_file_path}: #{e.message}"
      {}
    end

    # Read entire file (use with caution for large files)
    def read_all
      return "" unless exists?

      File.read(@log_file_path)
    rescue StandardError => e
      Rails.logger.error "Error reading entire log file #{@log_file_path}: #{e.message}"
      ""
    end

    # Get lines in a specific range
    def read_range(start_line:, end_line:)
      return [] unless exists?

      lines = []
      current_line = 0

      File.foreach(@log_file_path) do |line|
        current_line += 1
        next if current_line < start_line
        break if current_line > end_line

        lines << line.chomp
      end

      lines
    rescue StandardError => e
      Rails.logger.error "Error reading range from #{@log_file_path}: #{e.message}"
      []
    end

    # Class method to list all available logs of a specific type
    def self.all_logs(log_type)
      log_dir = LOG_DIRECTORIES.fetch(log_type) do
        raise ArgumentError, "Invalid log_type: #{log_type}. Must be one of: #{LOG_DIRECTORIES.keys.join(', ')}"
      end

      return [] unless log_dir.exist?

      log_files = Dir.glob(log_dir.join("**", "*.log")).sort

      log_files.map do |log_file|
        relative_path = Pathname.new(log_file)
                               .relative_path_from(log_dir)
                               .to_s
                               .sub(/\.log$/, "")

        reader = new(relative_path, log_type: log_type)

        {
          name: relative_path,
          display_name: relative_path.split("/").last.titleize,
          namespace: relative_path.include?("/") ? relative_path.split("/")[0..-2].join("/").titleize : nil,
          metadata: reader.metadata,
          level_stats: reader.level_stats
        }
      end
    end

    # Convenience class methods
    def self.all_job_logs
      all_logs(:job)
    end

    def self.all_service_logs
      all_logs(:service)
    end

    # Convenience class method to get log directory for a type
    def self.log_dir_for(log_type)
      LOG_DIRECTORIES.fetch(log_type)
    end

    private

    def default_metadata
      {
        exists: false,
        size: 0,
        size_mb: 0.0,
        modified_at: nil,
        line_count: 0,
        readable: false
      }
    end

    # Estimate line count efficiently for large files
    def estimate_line_count
      count = 0
      File.foreach(@log_file_path) { count += 1 }
      count
    rescue StandardError
      0
    end

    # Read last N lines from large file efficiently by reading chunks from end
    def tail_lines_from_large_file(lines)
      result = []
      chunk_size = 8192 # 8KB chunks
      position = File.size(@log_file_path)
      buffer = ""

      File.open(@log_file_path, "rb") do |file|
        while position > 0 && result.size < lines
          # Calculate chunk size (don't read before start of file)
          read_size = [ chunk_size, position ].min
          position -= read_size

          # Seek to position and read chunk
          file.seek(position)
          chunk = file.read(read_size)

          # Prepend to buffer
          buffer = chunk + buffer

          # Split into lines and keep last incomplete line in buffer
          lines_array = buffer.split("\n")

          # If we're not at start of file, keep first element as it might be incomplete
          if position > 0
            buffer = lines_array.shift || ""
          else
            buffer = ""
          end

          # Add lines to result (in reverse since we're reading backwards)
          result = lines_array.reverse + result

          # Trim to requested number of lines
          result = result.last(lines) if result.size > lines
        end
      end

      result.last(lines)
    end
  end
end
