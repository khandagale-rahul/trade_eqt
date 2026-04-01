class Strategies::ScheduleExecutionJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :strategy_execution
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 5.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    unless TradingDay.active?
      job_logger.warn "Market session is closed"
      return
    end

    log_job_start
    start_time = Time.zone.now
    scheduled_count = 0

    simulation_ids = Strategy.active_for_execution.where(status: :simulation).select(:id)
    live_authorized_ids = Strategy.active_for_execution
                                   .where(status: :live)
                                   .joins(:api_configuration)
                                   .merge(ApiConfiguration.active)
                                   .select(:id)

    Strategy.where(id: simulation_ids).or(Strategy.where(id: live_authorized_ids))
              .order(:status)
              .includes(:todays_execution, :user)
              .find_each do |strategy|
      execution = strategy.todays_execution || strategy.create_todays_execution(initiated_at: Time.current)

      job_logger.info({ message: "Scheduling scans for strategy", strategy_id: strategy.id, strategy_name: strategy.name, execution_id: execution.id })

      Strategies::ScanExitRuleJob.perform_async(execution.id)
      scheduled_count += 1

      unless strategy.user&.can_place_order_today?
        job_logger.info({ message: "Skipping entry scan - daily order limit reached", strategy_id: strategy.id })
        next
      end

      Strategies::ScanEntryRuleJob.perform_async(execution.id)
    end

    log_job_end(start_time: start_time, strategies_scheduled: scheduled_count)
  rescue => e
    log_job_error(e)
    raise
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end
end
