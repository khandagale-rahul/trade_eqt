# frozen_string_literal: true

class ExceptionLoggerMiddleware
  def initialize(app)
    @app = app
  end

  def call(env)
    @app.call(env)
  rescue StandardError => e
    ExceptionNotifier.notify(
      e,
      extra: { path: env["PATH_INFO"], method: env["REQUEST_METHOD"] },
      sentry: false
    )
    raise
  end
end
