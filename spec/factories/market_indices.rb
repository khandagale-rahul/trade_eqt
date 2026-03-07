FactoryBot.define do
  factory :market_index do
    title { Faker::Finance.stock_market }
    exchange { :nse }
  end
end
