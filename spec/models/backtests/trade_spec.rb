require "rails_helper"

RSpec.describe Backtests::Trade, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:backtest) }
    it { is_expected.to belong_to(:instrument) }
  end

  describe "enums" do
    it { is_expected.to define_enum_for(:position_type).with_values(long: 1, short: 2) }
    it { is_expected.to define_enum_for(:exit_reason).with_values(rule: 1, stop_loss: 2, end_of_data: 3) }
  end
end
