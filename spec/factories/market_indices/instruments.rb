FactoryBot.define do
  factory :market_indices_instrument, class: 'MarketIndices::Instrument' do
    association :market_index
    association :instrument
  end
end
