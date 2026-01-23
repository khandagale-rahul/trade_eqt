FactoryBot.define do
  factory :screener do
    association :user
    name { "Test Screener" }
    raw_rules { "close('day', 1) > 100" }

    # Skip validation for raw_rules in factory
    to_create { |instance| instance.save(validate: false) }
  end
end
