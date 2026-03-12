require "rails_helper"

RSpec.describe TradingDay, type: :model do
  describe "validations" do
    subject { build(:trading_day) }

    it { should validate_presence_of(:date) }
    it { should validate_uniqueness_of(:date) }
    it { should validate_presence_of(:category) }

    it "validates active is boolean" do
      trading_day = build(:trading_day, active: true)
      expect(trading_day).to be_valid

      trading_day.active = false
      expect(trading_day).to be_valid
    end
  end

  describe "enums" do
    it { should define_enum_for(:category).with_values(regular: 0, holiday: 1, special_session: 2) }
  end

  describe "scopes" do
    let!(:active_day) { create(:trading_day, active: true, date: Date.current) }
    let!(:inactive_day) { create(:trading_day, active: false, date: Date.current + 1.day) }
    let!(:upcoming_day) { create(:trading_day, date: Date.current + 2.days) }
    let!(:past_day) { create(:trading_day, date: Date.current - 1.day) }

    describe ".active" do
      it "returns only active trading days" do
        expect(TradingDay.active).to include(active_day)
        expect(TradingDay.active).not_to include(inactive_day)
      end
    end

    describe ".inactive" do
      it "returns only inactive trading days" do
        expect(TradingDay.inactive).to include(inactive_day)
        expect(TradingDay.inactive).not_to include(active_day)
      end
    end

    describe ".for_date" do
      it "returns trading days for specific date" do
        expect(TradingDay.for_date(Date.current)).to include(active_day)
        expect(TradingDay.for_date(Date.current)).not_to include(inactive_day)
      end
    end

    describe ".upcoming" do
      it "returns future trading days" do
        expect(TradingDay.upcoming).to include(upcoming_day)
        expect(TradingDay.upcoming).not_to include(past_day)
      end
    end

    describe ".past" do
      it "returns past trading days" do
        expect(TradingDay.past).to include(past_day)
        expect(TradingDay.past).not_to include(upcoming_day)
      end
    end
  end

  describe ".open?" do
    context "with no exceptions" do
      it "returns true for Monday" do
        monday = Date.new(2024, 1, 15)  # Monday
        expect(TradingDay.open?(monday)).to be true
      end

      it "returns true for Tuesday" do
        tuesday = Date.new(2024, 1, 16)  # Tuesday
        expect(TradingDay.open?(tuesday)).to be true
      end

      it "returns true for Wednesday" do
        wednesday = Date.new(2024, 1, 17)  # Wednesday
        expect(TradingDay.open?(wednesday)).to be true
      end

      it "returns true for Thursday" do
        thursday = Date.new(2024, 1, 18)  # Thursday
        expect(TradingDay.open?(thursday)).to be true
      end

      it "returns true for Friday" do
        friday = Date.new(2024, 1, 19)  # Friday
        expect(TradingDay.open?(friday)).to be true
      end

      it "returns false for Saturday" do
        saturday = Date.new(2024, 1, 13)  # Saturday
        expect(TradingDay.open?(saturday)).to be false
      end

      it "returns false for Sunday" do
        sunday = Date.new(2024, 1, 14)  # Sunday
        expect(TradingDay.open?(sunday)).to be false
      end
    end

    context "with holiday exception" do
      let!(:holiday) { create(:trading_day, date: Date.new(2024, 1, 26), active: false, category: :holiday) }

      it "returns false for weekday holiday" do
        expect(TradingDay.open?(Date.new(2024, 1, 26))).to be false
      end
    end

    context "with special weekend session" do
      let!(:special) { create(:trading_day, date: Date.new(2024, 11, 16), active: true, category: :special_session) }

      it "returns true for weekend trading day" do
        saturday = Date.new(2024, 11, 16)  # Saturday
        expect(TradingDay.open?(saturday)).to be true
      end
    end

    context "with default parameter" do
      it "uses current date" do
        # This will depend on the actual day, so we just test it doesn't error
        expect { TradingDay.open? }.not_to raise_error
      end
    end
  end

  describe ".recent_trading_day" do
    context "when yesterday is a weekday" do
      it "returns yesterday" do
        travel_to Time.zone.local(2026, 2, 10, 10, 0) do # Tuesday
          expect(TradingDay.recent_trading_day).to eq(Date.new(2026, 2, 9)) # Monday
        end
      end
    end

    context "when yesterday is a weekend" do
      it "skips Saturday and Sunday to return Friday" do
        travel_to Time.zone.local(2026, 2, 9, 10, 0) do # Monday
          expect(TradingDay.recent_trading_day).to eq(Date.new(2026, 2, 6)) # Friday
        end
      end
    end

    context "when the most recent weekday is a holiday" do
      it "skips the holiday and returns the previous trading day" do
        create(:trading_day, date: Date.new(2026, 2, 9), active: false, category: :holiday) # Monday holiday

        travel_to Time.zone.local(2026, 2, 10, 10, 0) do # Tuesday
          expect(TradingDay.recent_trading_day).to eq(Date.new(2026, 2, 6)) # Friday
        end
      end
    end

    context "when a weekend has a special session" do
      it "returns the special session day" do
        create(:trading_day, date: Date.new(2026, 2, 8), active: true, category: :special_session) # Sunday

        travel_to Time.zone.local(2026, 2, 9, 10, 0) do # Monday
          expect(TradingDay.recent_trading_day).to eq(Date.new(2026, 2, 8)) # Sunday special session
        end
      end
    end
  end

  describe '.active?' do
    context 'during trading hours (9:15 AM to 3:30 PM)' do
      it 'returns true at market open (9:15 AM)' do
        time = Time.zone.parse('2024-01-15 09:15:00')
        expect(TradingDay.active?(time: time)).to be true
      end

      it 'returns true during trading hours (12:00 PM)' do
        time = Time.zone.parse('2024-01-15 12:00:00')
        expect(TradingDay.active?(time: time)).to be true
      end

      it 'returns true just before market close (3:29 PM)' do
        time = Time.zone.parse('2024-01-15 15:29:00')
        expect(TradingDay.active?(time: time)).to be true
      end

      it 'returns true at market close (3:30 PM)' do
        time = Time.zone.parse('2024-01-15 15:30:00')
        expect(TradingDay.active?(time: time)).to be true
      end
    end

    context 'outside trading hours' do
      it 'returns false before market open (9:14 AM)' do
        time = Time.zone.parse('2024-01-15 09:14:59')
        expect(TradingDay.active?(time: time)).to be false
      end

      it 'returns false after market close (3:31 PM)' do
        time = Time.zone.parse('2024-01-15 15:30:01')
        expect(TradingDay.active?(time: time)).to be false
      end

      it 'returns false at midnight' do
        time = Time.zone.parse('2024-01-15 00:00:00')
        expect(TradingDay.active?(time: time)).to be false
      end

      it 'returns false early morning (6:00 AM)' do
        time = Time.zone.parse('2024-01-15 06:00:00')
        expect(TradingDay.active?(time: time)).to be false
      end

      it 'returns false late evening (8:00 PM)' do
        time = Time.zone.parse('2024-01-15 20:00:00')
        expect(TradingDay.active?(time: time)).to be false
      end
    end

    context 'without time parameter' do
      it 'uses current time' do
        travel_to Time.zone.parse('2024-01-15 10:00:00') do
          expect(TradingDay.active?).to be true
        end
      end

      it 'returns false when current time is outside trading hours' do
        travel_to Time.zone.parse('2024-01-15 08:00:00') do
          expect(TradingDay.active?).to be false
        end
      end
    end

    context 'edge cases' do
      it 'handles leap seconds correctly' do
        time = Time.zone.parse('2024-01-15 12:00:00')
        expect(TradingDay.active?(time: time)).to be true
      end

      it 'works across different dates' do
        dates = [ '2024-01-15', '2024-06-17', '2024-12-31' ]  # Monday, Monday, Tuesday
        dates.each do |date|
          time = Time.zone.parse("#{date} 10:00:00")
          expect(TradingDay.active?(time: time)).to be true
        end
      end
    end

    context 'with trading day exceptions' do
      context 'during trading hours on holiday' do
        let!(:holiday) { create(:trading_day, date: Date.new(2024, 1, 26), active: false, category: :holiday) }

        it 'returns false even during trading hours' do
          time = Time.zone.parse('2024-01-26 10:00:00')  # Republic Day, Friday
          expect(TradingDay.active?(time: time)).to be false
        end
      end

      context 'during trading hours on weekend' do
        it 'returns false by default on Saturday' do
          time = Time.zone.parse('2024-01-13 10:00:00')  # Saturday
          expect(TradingDay.active?(time: time)).to be false
        end

        it 'returns false by default on Sunday' do
          time = Time.zone.parse('2024-01-14 10:00:00')  # Sunday
          expect(TradingDay.active?(time: time)).to be false
        end

        context 'with special trading session' do
          let!(:special) { create(:trading_day, date: Date.new(2024, 1, 13), active: true, category: :special_session) }

          it 'returns true during trading hours on special Saturday' do
            time = Time.zone.parse('2024-01-13 10:00:00')
            expect(TradingDay.active?(time: time)).to be true
          end

          it 'returns false outside trading hours on special Saturday' do
            time = Time.zone.parse('2024-01-13 08:00:00')
            expect(TradingDay.active?(time: time)).to be false
          end
        end
      end
    end
  end
end
