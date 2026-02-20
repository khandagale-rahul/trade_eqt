# frozen_string_literal: true

RSpec.configure do |config|
  config.before(:suite) do
    if defined?(Mongoid)
      begin
        Mongoid.purge!
      rescue Mongo::Error::NoServerAvailable => e
        warn "[Mongoid] MongoDB not available for test cleanup: #{e.message}"
      end
    end
  end

  config.after(:each) do
    if defined?(Mongoid)
      begin
        Mongoid.purge!
      rescue Mongo::Error::NoServerAvailable
        # MongoDB unavailable — skip cleanup
      end
    end
  end
end
