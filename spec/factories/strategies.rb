FactoryBot.define do
  factory :strategy do
    association :user
    name { "Test Strategy" }
    status { :draft }
    entry_rule { "close('day', 1) > 100" }
    exit_rule { "close('day', 1) < 50" }
    quantity_mode { :fixed }
    product_type { :intraday }

    trait :custom do
      pre_scan_type { "custom" }

      transient do
        skip_pre_rule_execution { false }
      end

      after(:build) do |strategy, evaluator|
        unless evaluator.skip_pre_rule_execution
          strategy.pre_rule_execution = build(:rule_execution,
                                              source: strategy,
                                              system_tag: "pre_rule",
                                              executed_raw_rule: "na")
        end
      end
    end

    trait :screener_based do
      pre_scan_type { "screener_based" }
    end

    trait :live do
      association :api_configuration
      status { :live }
      entry_order_type { :market }
      exit_order_type { :sl_m }
      product_type { :intraday }
      position_type { :long }
      quantity { 1 }
      quantity_mode { :fixed }
    end

    trait :with_stop_loss do
      stop_loss_enabled { true }
      stop_loss_percentage { 2.0 }
    end

    trait :with_trailing_sl do
      stop_loss_enabled { true }
      stop_loss_percentage { 2.0 }
      trailing_sl_enabled { true }
      trail_percentage { 1.0 }
    end

    trait :simulation do
      association :api_configuration
      status { :simulation }
      entry_order_type { :market }
      exit_order_type { :sl_m }
      product_type { :intraday }
      position_type { :long }
      quantity { 1 }
      quantity_mode { :fixed }
    end
  end
end
