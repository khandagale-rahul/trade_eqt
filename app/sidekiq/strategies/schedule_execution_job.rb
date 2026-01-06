class Strategies::ScheduleExecutionJob
  include Sidekiq::Job

  def perform(*args)
    # Do something
  end
end
