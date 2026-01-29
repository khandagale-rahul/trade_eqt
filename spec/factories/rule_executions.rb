FactoryBot.define do
  factory :rule_execution do
    association :source, factory: :screener
    executed_raw_rule { "close('day', 1) > 100" }
    system_tag { "screener_rule" }
  end
end
