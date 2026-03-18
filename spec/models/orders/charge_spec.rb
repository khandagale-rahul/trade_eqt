require "rails_helper"

RSpec.describe Orders::Charge, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:order) }
  end

  describe "validations" do
    subject { build(:order_charge) }

    it { is_expected.to validate_presence_of(:transaction_tax_type) }
    it { is_expected.to validate_inclusion_of(:transaction_tax_type).in_array(%w[stt ctt]) }
    it { is_expected.to validate_numericality_of(:total).is_greater_than_or_equal_to(0) }
  end

  describe "table name" do
    it "uses the order_ prefix" do
      expect(described_class.table_name).to eq("order_charges")
    end
  end
end
