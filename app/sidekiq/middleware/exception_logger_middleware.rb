# frozen_string_literal: true

module Middleware
  class ExceptionLoggerMiddleware
    def call(worker, job, _queue)
      yield
    rescue StandardError => e
      ExceptionNotifier.notify(
        e,
        extra: { job_class: job["class"], jid: job["jid"] },
        sentry: false
      )
      raise
    end
  end
end
