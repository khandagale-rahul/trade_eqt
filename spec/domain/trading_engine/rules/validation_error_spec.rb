require 'rails_helper'

RSpec.describe TradingEngine::Rules::ValidationError do
  describe 'inheritance' do
    it 'inherits from StandardError' do
      expect(described_class.ancestors).to include(StandardError)
    end
  end

  describe 'behavior' do
    it 'can be raised with a message' do
      expect {
        raise described_class, 'Test error message'
      }.to raise_error(described_class, 'Test error message')
    end

    it 'can be rescued as StandardError' do
      error_message = nil

      begin
        raise described_class, 'Validation failed'
      rescue StandardError => e
        error_message = e.message
      end

      expect(error_message).to eq('Validation failed')
    end
  end
end
