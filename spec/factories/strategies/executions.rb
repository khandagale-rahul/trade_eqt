FactoryBot.define do
  factory :strategies_execution, class: 'Strategies::Execution' do
    association :strategy
  end
end
