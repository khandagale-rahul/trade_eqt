module Sidekiq
  module Middleware
    class JobLoggerMiddleware
      def call(worker, _job, _queue)
        Thread.current[:job_logger] = worker.job_logger if worker.respond_to?(:job_logger)
        yield
      ensure
        Thread.current[:job_logger] = nil
      end
    end
  end
end
