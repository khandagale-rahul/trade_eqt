FactoryBot.define do
  factory :instrument do
    sequence(:symbol) { |n| "STOCK#{n}" }
    sequence(:name) { |n| "Stock #{n}" }
    sequence(:isin) { |n| "INE000A0#{n.to_s.rjust(4, '0')}" }
    status { :active }
    mis_eligible { false }

    trait :mis_eligible do
      mis_eligible { true }
    end

    trait :tradeable do
      status { :active }
      mis_eligible { true }
    end
  end
end
