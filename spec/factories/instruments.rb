FactoryBot.define do
  factory :instrument do
    sequence(:symbol) { |n| "STOCK#{n}" }
    sequence(:name) { |n| "Stock #{n}" }
    sequence(:isin) { |n| "INE000A0#{n.to_s.rjust(4, '0')}" }
    status { :active }
  end
end
