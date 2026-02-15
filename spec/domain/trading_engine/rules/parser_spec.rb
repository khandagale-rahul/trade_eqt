require 'rails_helper'

RSpec.describe TradingEngine::Rules::Parser do
  describe '.parse' do
    context 'with simple comparisons' do
      it 'parses a less than comparison' do
        result = described_class.parse("close('day', 1) < 100")

        expect(result).to be_a(Hash)
        expect(result[:op]).to eq('<')
        expect(result[:left][:fn]).to eq('close')
        expect(result[:left][:parameters]).to eq([ 'day', 1 ])
        expect(result[:right]).to eq(100)
      end

      it 'parses a greater than comparison' do
        result = described_class.parse("close('day', 1) > 50")

        expect(result[:op]).to eq('>')
        expect(result[:right]).to eq(50)
      end

      it 'parses less than or equal comparison' do
        result = described_class.parse("open('5min', 0) <= 200")

        expect(result[:op]).to eq('<=')
        expect(result[:left][:fn]).to eq('open')
      end

      it 'parses greater than or equal comparison' do
        result = described_class.parse("high('day', 2) >= 150")

        expect(result[:op]).to eq('>=')
      end

      it 'parses equality comparison' do
        result = described_class.parse("low('15min', 1) == 100")

        expect(result[:op]).to eq('==')
      end

      it 'parses inequality comparison' do
        result = described_class.parse("close('hour', 0) != 75")

        expect(result[:op]).to eq('!=')
      end
    end

    context 'with logical operators' do
      it 'parses AND conditions' do
        result = described_class.parse("close('day', 1) > 100 && open('day', 1) < 150")

        expect(result[:op]).to eq('&&')
        expect(result[:left][:op]).to eq('>')
        expect(result[:right][:op]).to eq('<')
      end

      it 'parses OR conditions' do
        result = described_class.parse("close('day', 1) > 100 || close('day', 1) < 50")

        expect(result[:op]).to eq('||')
      end
    end

    context 'with parentheses' do
      it 'handles parenthesized expressions' do
        result = described_class.parse("(close('day', 1) > 100)")

        expect(result[:op]).to eq('>')
        expect(result[:left][:fn]).to eq('close')
      end
    end

    context 'with function calls' do
      it 'parses function with string and integer parameters' do
        result = described_class.parse("close('day', 1) > 0")

        expect(result[:left][:fn]).to eq('close')
        expect(result[:left][:parameters]).to eq([ 'day', 1 ])
      end

      it 'parses function with default candle number' do
        result = described_class.parse("high('5min', 0) > 0")

        expect(result[:left][:parameters]).to eq([ '5min', 0 ])
      end
    end

    context 'with two function comparisons' do
      it 'parses comparison between two functions' do
        result = described_class.parse("close('day', 1) > open('day', 1)")

        expect(result[:op]).to eq('>')
        expect(result[:left][:fn]).to eq('close')
        expect(result[:right][:fn]).to eq('open')
      end
    end

    context 'with float values' do
      it 'parses float literals' do
        result = described_class.parse("close('day', 1) > 100.5")

        expect(result[:right]).to eq(100.5)
        expect(result[:right]).to be_a(Float)
      end
    end

    context 'with arithmetic operators' do
      it 'parses addition' do
        result = described_class.parse("close('day', 0) + 10 > 100")

        expect(result[:op]).to eq('>')
        expect(result[:left][:op]).to eq('+')
      end

      it 'parses multiplication' do
        result = described_class.parse("close('day', 0) * 1.5 > 100")

        expect(result[:left][:op]).to eq('*')
      end
    end

    context 'with invalid expressions' do
      it 'raises error for unsupported AST nodes' do
        expect { described_class.parse("class Foo; end") }.to raise_error(RuntimeError, /Unsupported AST node/)
      end
    end
  end
end
