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

    context 'with if/elsif/else' do
      it 'parses a simple if/end' do
        result = described_class.parse("if ltp() > 100\n  close('day', 1) > 90\nend")

        expect(result[:type]).to eq(:if)
        expect(result[:condition][:op]).to eq('>')
        expect(result[:condition][:left][:fn]).to eq('ltp')
        expect(result[:true_branch][:op]).to eq('>')
        expect(result[:true_branch][:left][:fn]).to eq('close')
        expect(result[:false_branch]).to be_nil
      end

      it 'parses if/else/end' do
        result = described_class.parse("if ltp() > 100\n  close('day', 1) > 90\nelse\n  ltp() > 50\nend")

        expect(result[:type]).to eq(:if)
        expect(result[:condition][:op]).to eq('>')
        expect(result[:true_branch][:left][:fn]).to eq('close')
        expect(result[:false_branch][:op]).to eq('>')
        expect(result[:false_branch][:left][:fn]).to eq('ltp')
      end

      it 'parses if/elsif/else/end as nested :if nodes' do
        rule = "if ltp() > 200\n  close('day', 1) > 190\nelsif ltp() > 100\n  close('day', 1) > 90\nelse\n  ltp() > 50\nend"
        result = described_class.parse(rule)

        expect(result[:type]).to eq(:if)
        expect(result[:condition][:left][:fn]).to eq('ltp')
        expect(result[:true_branch][:left][:fn]).to eq('close')

        elsif_node = result[:false_branch]
        expect(elsif_node[:type]).to eq(:if)
        expect(elsif_node[:condition][:left][:fn]).to eq('ltp')
        expect(elsif_node[:true_branch][:left][:fn]).to eq('close')
        expect(elsif_node[:false_branch][:left][:fn]).to eq('ltp')
      end

      it 'raises error when if body contains multiple expressions' do
        expect {
          described_class.parse("if ltp() > 100\n  ltp() > 50\n  ltp() > 60\nend")
        }.to raise_error(RuntimeError, /single expression/)
      end

      it 'parses condition with arithmetic in branches' do
        rule = "if ltp() > 100\n  ltp() > close('day', 1) * 1.02\nend"
        result = described_class.parse(rule)

        expect(result[:type]).to eq(:if)
        expect(result[:true_branch][:right][:op]).to eq('*')
        expect(result[:true_branch][:right][:right]).to eq(1.02)
      end
    end
  end
end
