FactoryBot.define do
  factory :notification do
    association :notifiable, factory: :user
    association :recipient, factory: :user
    message { "Test notification message" }
    status { :pending }
    type { "Notification" }
  end
end
