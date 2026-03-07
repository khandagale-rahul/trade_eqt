require 'rails_helper'

RSpec.describe MarketIndices::Instrument, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:market_index) }
    it { is_expected.to belong_to(:instrument) }
  end

  describe 'uniqueness constraint' do
    it 'does not allow duplicate market_index + instrument pairs' do
      existing = create(:market_indices_instrument)
      duplicate = build(:market_indices_instrument, market_index: existing.market_index, instrument: existing.instrument)
      expect { duplicate.save! }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
