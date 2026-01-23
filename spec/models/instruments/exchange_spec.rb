require 'rails_helper'

RSpec.describe Instruments::Exchange, type: :model do
  describe 'associations' do
    it { should belong_to(:instrument) }
  end

  describe 'enums' do
    it { should define_enum_for(:exchange).with_values(nse: 1, bse: 2) }
  end

  describe 'creating exchange instruments' do
    it 'can create with valid attributes' do
      exchange_instrument = create(:instruments_exchange)

      expect(exchange_instrument).to be_persisted
      expect(exchange_instrument.exchange).to eq('nse')
    end

    it 'can create with bse exchange' do
      exchange_instrument = create(:instruments_exchange, :bse)

      expect(exchange_instrument).to be_persisted
      expect(exchange_instrument.exchange).to eq('bse')
    end
  end
end
