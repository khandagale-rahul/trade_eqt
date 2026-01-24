require 'rails_helper'

RSpec.describe TechnicalIndicators::CurrentTime do
  subject { described_class.new }

  describe '#current_time' do
    it 'returns current time' do
      freeze_time = Time.zone.local(2024, 1, 15, 10, 30, 0)

      travel_to(freeze_time) do
        expect(subject.current_time).to be_within(1.second).of(freeze_time)
      end
    end

    it 'returns Time object' do
      expect(subject.current_time).to be_a(Time)
    end
  end
end
