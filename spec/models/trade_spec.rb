require "rails_helper"

RSpec.describe Trade, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:order) }
  end

  describe "validations" do
    subject { build(:trade) }

    it { is_expected.to validate_presence_of(:quantity) }
    it { is_expected.to validate_presence_of(:price) }
    it { is_expected.to validate_presence_of(:transaction_type) }
    it { is_expected.to validate_presence_of(:traded_at) }
    it { is_expected.to validate_numericality_of(:quantity).is_greater_than(0) }
    it { is_expected.to validate_numericality_of(:price).is_greater_than(0) }
  end

  describe "enums" do
    it { is_expected.to define_enum_for(:transaction_type).with_values(buy: 1, sell: 2).with_prefix }
  end

  describe "scopes" do
    describe ".today" do
      it "returns only trades from today" do
        today_trade = create(:trade, traded_at: Time.current)
        yesterday_trade = create(:trade, traded_at: 1.day.ago)

        expect(Trade.today).to include(today_trade)
        expect(Trade.today).not_to include(yesterday_trade)
      end
    end
  end

  describe "instance methods" do
    describe "#transaction_type_buy?" do
      it "returns true for buy trades" do
        trade = build(:trade, transaction_type: "buy")
        expect(trade).to be_transaction_type_buy
      end

      it "returns false for sell trades" do
        trade = build(:trade, :sell)
        expect(trade).not_to be_transaction_type_buy
      end
    end

    describe "#transaction_type_sell?" do
      it "returns true for sell trades" do
        trade = build(:trade, :sell)
        expect(trade).to be_transaction_type_sell
      end

      it "returns false for buy trades" do
        trade = build(:trade, transaction_type: "buy")
        expect(trade).not_to be_transaction_type_sell
      end
    end
  end
end
