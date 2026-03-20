require "rails_helper"

RSpec.describe Backtests::Instrument, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:backtest) }
    it { is_expected.to belong_to(:instrument) }
  end

  describe "uniqueness" do
    it "prevents duplicate instrument per backtest" do
      backtest = create(:backtest)
      instrument = create(:instrument)
      create(:backtests_instrument, backtest: backtest, instrument: instrument)

      duplicate = build(:backtests_instrument, backtest: backtest, instrument: instrument)
      expect { duplicate.save! }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
