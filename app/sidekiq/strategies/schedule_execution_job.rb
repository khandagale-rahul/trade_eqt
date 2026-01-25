class Strategies::ScheduleExecutionJob
  include Sidekiq::Job

  def perform
    Strategy.deployed.includes(:todays_execution).find_each do |strategy|
      execution = strategy.todays_execution || strategy.create_todays_execution(initiated_at: Time.current)

      Strategies::ScanEntryRuleJob.perform_async(execution.id)
      Strategies::ScanExitRuleJob.perform_async(execution.id)
    end
  end
end
