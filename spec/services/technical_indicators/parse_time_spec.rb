require 'rails_helper'

RSpec.describe TechnicalIndicators::ParseTime do
  subject { described_class.new }

  describe '#parse_time' do
    it 'returns a Time object' do
      result = subject.parse_time(14, 30)
      expect(result).to be_a(Time)
    end

    it 'sets the hour correctly' do
      result = subject.parse_time(14, 30)
      expect(result.hour).to eq(14)
    end

    it 'uses current date' do
      freeze_time = Time.zone.local(2024, 1, 15, 10, 30, 0)

      travel_to(freeze_time) do
        result = subject.parse_time(14, 30)

        expect(result.year).to eq(2024)
        expect(result.month).to eq(1)
        expect(result.day).to eq(15)
      end
    end

    it 'accepts hour as string' do
      result = subject.parse_time('14', 30)
      expect(result.hour).to eq(14)
    end
  end
end
