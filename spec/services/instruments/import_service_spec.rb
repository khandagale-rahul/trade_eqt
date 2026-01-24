require 'rails_helper'

RSpec.describe Instruments::ImportService do
  describe '#call' do
    it 'delegates to the source import method' do
      source = double('source')
      expect(source).to receive(:import).and_return(true)

      service = described_class.new(source)
      result = service.call

      expect(result).to be true
    end

    it 'works with any object that responds to import' do
      nse_source = double('nse_source', import: :nse_result)
      bse_source = double('bse_source', import: :bse_result)

      expect(described_class.new(nse_source).call).to eq(:nse_result)
      expect(described_class.new(bse_source).call).to eq(:bse_result)
    end
  end
end
