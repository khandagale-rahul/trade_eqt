require 'rails_helper'

RSpec.describe MarketIndex, type: :model do
  describe 'associations' do
    it { is_expected.to have_many(:market_indices_instruments).class_name('MarketIndices::Instrument').dependent(:delete_all) }
    it { is_expected.to have_many(:instruments).through(:market_indices_instruments) }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:title) }
  end

  describe 'enums' do
    it { is_expected.to define_enum_for(:exchange).with_values(nse: 1, bse: 2) }
  end
end
