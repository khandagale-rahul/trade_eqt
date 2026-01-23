require 'rails_helper'

RSpec.describe Instruments::Broker, type: :model do
  describe 'associations' do
    it { should belong_to(:instrument) }
  end

  describe 'enums' do
    it { should define_enum_for(:broker).with_values(zerodha: 1) }
    it { should define_enum_for(:exchange).with_values(nse: 1, bse: 2) }
  end

  describe 'validations' do
    it { should validate_presence_of(:token) }
    it { should validate_presence_of(:broker) }
    it { should validate_presence_of(:exchange) }
  end

  describe 'creating broker instruments' do
    let(:instrument) { create(:instrument) }

    it 'can create with valid attributes' do
      broker_instrument = Instruments::Broker.create(
        instrument: instrument,
        token: '123456',
        broker: :zerodha,
        exchange: :nse
      )

      expect(broker_instrument).to be_valid
      expect(broker_instrument.token).to eq('123456')
      expect(broker_instrument.broker).to eq('zerodha')
      expect(broker_instrument.exchange).to eq('nse')
    end
  end
end
