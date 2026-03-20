require "rails_helper"

RSpec.describe Backtest, type: :model do
  subject { build(:backtest) }

  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to have_many(:backtests_instruments).dependent(:destroy) }
    it { is_expected.to have_many(:instruments).through(:backtests_instruments) }
    it { is_expected.to have_many(:trades).dependent(:destroy) }
  end

  describe "validations" do
    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:entry_rule) }
    it { is_expected.to validate_presence_of(:exit_rule) }
    it { is_expected.to validate_presence_of(:start_date) }
    it { is_expected.to validate_presence_of(:end_date) }

    context "when end_date is before start_date" do
      it "is invalid" do
        backtest = build(:backtest, start_date: Date.today, end_date: Date.yesterday)
        expect(backtest).not_to be_valid
        expect(backtest.errors[:end_date]).to include("must be after start date")
      end
    end

    context "when end_date equals start_date" do
      it "is invalid" do
        today = Date.today
        backtest = build(:backtest, start_date: today, end_date: today)
        expect(backtest).not_to be_valid
      end
    end

    context "with stop_loss_enabled" do
      it "requires stop_loss_percentage" do
        backtest = build(:backtest, stop_loss_enabled: true, stop_loss_percentage: nil)
        expect(backtest).not_to be_valid
        expect(backtest.errors[:stop_loss_percentage]).to be_present
      end

      it "validates percentage range" do
        backtest = build(:backtest, stop_loss_enabled: true, stop_loss_percentage: 6.0)
        expect(backtest).not_to be_valid
      end

      it "accepts valid percentage" do
        backtest = build(:backtest, :with_stop_loss)
        expect(backtest).to be_valid
      end
    end

    context "without stop_loss_enabled" do
      it "does not require stop_loss_percentage" do
        backtest = build(:backtest, stop_loss_enabled: false, stop_loss_percentage: nil)
        expect(backtest).to be_valid
      end
    end
  end

  describe "rule validation" do
    it "validates entry_rule syntax" do
      backtest = build(:backtest, entry_rule: "invalid_fn()")
      expect(backtest).not_to be_valid
      expect(backtest.errors[:entry_rule]).to be_present
    end

    it "validates exit_rule syntax" do
      backtest = build(:backtest, exit_rule: "invalid_fn()")
      expect(backtest).not_to be_valid
      expect(backtest.errors[:exit_rule]).to be_present
    end

    it "accepts valid rules" do
      backtest = build(:backtest,
                       entry_rule: "close('day', 1) > 100",
                       exit_rule: "close('day', 0) < 90")
      expect(backtest).to be_valid
    end

    it "skips validation when rule hasn't changed" do
      backtest = create(:backtest)
      backtest.name = "Updated name"
      expect(backtest).to be_valid
    end
  end

  describe "enums" do
    it { is_expected.to define_enum_for(:position_type).with_values(long: 1, short: 2) }
    it { is_expected.to define_enum_for(:status).with_values(pending: 0, running: 1, completed: 2, failed: 3) }
  end

  describe "#duration_seconds" do
    it "returns nil when timestamps are missing" do
      expect(subject.duration_seconds).to be_nil
    end

    it "returns duration in seconds" do
      backtest = build(:backtest, started_at: 1.hour.ago, completed_at: Time.current)
      expect(backtest.duration_seconds).to be_within(1).of(3600)
    end
  end
end
