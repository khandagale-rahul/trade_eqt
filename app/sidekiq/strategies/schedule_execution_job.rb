class Strategies::ScheduleExecutionJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    Strategy.deployed.includes(:todays_execution).find_each do |strategy|
      execution = strategy.todays_execution || strategy.create_todays_execution(initiated_at: Time.current)

      Strategies::ScanEntryRuleJob.perform_async(execution.id)
      Strategies::ScanExitRuleJob.perform_async(execution.id)
    end
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end
end
