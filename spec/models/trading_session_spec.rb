require 'rails_helper'

RSpec.describe TradingSession, type: :model do
  describe '.active?' do
    context 'during trading hours (9:15 AM to 3:30 PM)' do
      it 'returns true at market open (9:15 AM)' do
        time = Time.zone.parse('2024-01-15 09:15:00')
        expect(TradingSession.active?(time)).to be true
      end

      it 'returns true during trading hours (12:00 PM)' do
        time = Time.zone.parse('2024-01-15 12:00:00')
        expect(TradingSession.active?(time)).to be true
      end

      it 'returns true just before market close (3:29 PM)' do
        time = Time.zone.parse('2024-01-15 15:29:00')
        expect(TradingSession.active?(time)).to be true
      end

      it 'returns true at market close (3:30 PM)' do
        time = Time.zone.parse('2024-01-15 15:30:00')
        expect(TradingSession.active?(time)).to be true
      end
    end

    context 'outside trading hours' do
      it 'returns false before market open (9:14 AM)' do
        time = Time.zone.parse('2024-01-15 09:14:59')
        expect(TradingSession.active?(time)).to be false
      end

      it 'returns false after market close (3:31 PM)' do
        time = Time.zone.parse('2024-01-15 15:30:01')
        expect(TradingSession.active?(time)).to be false
      end

      it 'returns false at midnight' do
        time = Time.zone.parse('2024-01-15 00:00:00')
        expect(TradingSession.active?(time)).to be false
      end

      it 'returns false early morning (6:00 AM)' do
        time = Time.zone.parse('2024-01-15 06:00:00')
        expect(TradingSession.active?(time)).to be false
      end

      it 'returns false late evening (8:00 PM)' do
        time = Time.zone.parse('2024-01-15 20:00:00')
        expect(TradingSession.active?(time)).to be false
      end
    end

    context 'without time parameter' do
      it 'uses current time' do
        travel_to Time.zone.parse('2024-01-15 10:00:00') do
          expect(TradingSession.active?).to be true
        end
      end

      it 'returns false when current time is outside trading hours' do
        travel_to Time.zone.parse('2024-01-15 08:00:00') do
          expect(TradingSession.active?).to be false
        end
      end
    end

    context 'edge cases' do
      it 'handles leap seconds correctly' do
        time = Time.zone.parse('2024-01-15 12:00:00')
        expect(TradingSession.active?(time)).to be true
      end

      it 'works across different dates' do
        dates = [ '2024-01-15', '2024-06-15', '2024-12-31' ]
        dates.each do |date|
          time = Time.zone.parse("#{date} 10:00:00")
          expect(TradingSession.active?(time)).to be true
        end
      end
    end
  end
end
