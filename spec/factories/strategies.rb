FactoryBot.define do
  factory :strategy do
    association :user
    name { "Test Strategy" }
    status { :draft }

    trait :custom do
      pre_scan_type { "custom" }
      association :pre_rule_execution, factory: :rule_execution
    end

    trait :screener_based do
      pre_scan_type { "screener_based" }
    end
  end
end
