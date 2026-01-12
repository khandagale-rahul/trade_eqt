class Zerodha::Websocket::StartJob
  include Sidekiq::Job

  def perform(*args)
    # Do something
  end
end
