# frozen_string_literal: true

require Rails.root.join("app/middleware/exception_logger_middleware")

Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, ExceptionLoggerMiddleware
