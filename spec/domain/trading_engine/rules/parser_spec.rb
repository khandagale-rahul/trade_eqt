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
        result = described_class.parse("open('5minute', 0) <= 200")

        expect(result[:op]).to eq('<=')
        expect(result[:left][:fn]).to eq('open')
      end

      it 'parses greater than or equal comparison' do
        result = described_class.parse("high('day', 2) >= 150")

        expect(result[:op]).to eq('>=')
      end

      it 'parses equality comparison' do
        result = described_class.parse("low('15minute', 1) == 100")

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
        result = described_class.parse("high('5minute', 0) > 0")

        expect(result[:left][:parameters]).to eq([ '5minute', 0 ])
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

    context 'with variable assignments' do
      it 'substitutes a variable storing an indicator call' do
        result = described_class.parse("prev_close = close('day', 1)\nprev_close > 100")

        expect(result[:op]).to eq('>')
        expect(result[:left][:fn]).to eq('close')
        expect(result[:left][:parameters]).to eq([ 'day', 1 ])
        expect(result[:right]).to eq(100)
      end

      it 'substitutes a variable storing an arithmetic expression' do
        result = described_class.parse("threshold = close('day', 1) * 1.02\nltp() > threshold")

        expect(result[:op]).to eq('>')
        expect(result[:left][:fn]).to eq('ltp')
        expect(result[:right][:op]).to eq('*')
        expect(result[:right][:left][:fn]).to eq('close')
        expect(result[:right][:right]).to eq(1.02)
      end

      it 'substitutes a variable storing a literal' do
        result = described_class.parse("target = 100\nclose('day', 1) > target")

        expect(result[:op]).to eq('>')
        expect(result[:right]).to eq(100)
      end

      it 'substitutes multiple variables' do
        result = described_class.parse("pc = close('day', 1)\npo = open('day', 1)\npc > po")

        expect(result[:op]).to eq('>')
        expect(result[:left][:fn]).to eq('close')
        expect(result[:right][:fn]).to eq('open')
      end

      it 'substitutes a variable used on both sides of a logical expression' do
        result = described_class.parse("pc = close('day', 1)\npc > 100 && pc < 200")

        expect(result[:op]).to eq('&&')
        expect(result[:left][:left][:fn]).to eq('close')
        expect(result[:right][:left][:fn]).to eq('close')
        # Deep clone — the two subtrees must be separate objects
        expect(result[:left][:left]).not_to be(result[:right][:left])
      end

      it 'substitutes a variable used inside an if condition and branch' do
        rule = "pc = close('day', 1)\nif ltp() > pc\n  ltp() > pc * 1.02\nend"
        result = described_class.parse(rule)

        expect(result[:type]).to eq(:if)
        expect(result[:condition][:right][:fn]).to eq('close')
        expect(result[:true_branch][:right][:left][:fn]).to eq('close')
      end

      it 'raises an error when a variable is reassigned' do
        expect {
          described_class.parse("x = close('day', 1)\nx = close('day', 2)\nx > 100")
        }.to raise_error(RuntimeError, /already assigned and cannot be reassigned/)
      end

      it 'raises an error for an undefined variable reference' do
        expect {
          described_class.parse("prev_close > 100")
        }.to raise_error(RuntimeError, /Undefined variable: 'prev_close'/)
      end

      it 'raises an error when the variable name conflicts with an indicator name' do
        expect {
          described_class.parse("close = 100\nclose > 50")
        }.to raise_error(RuntimeError, /conflicts with a built-in indicator/)
      end

      it 'raises an error when the rule has invalid syntax (e.g. assigning to a keyword)' do
        # Ruby keywords cannot be used as variable names; Ripper returns nil for invalid syntax
        expect {
          described_class.parse("if = close('day', 1)\nif > 100")
        }.to raise_error(RuntimeError, /Invalid rule syntax/)
      end

      it 'raises an error when the rule ends with an assignment' do
        expect {
          described_class.parse("pc = close('day', 1)")
        }.to raise_error(RuntimeError, /must end with a boolean expression/)
      end

      it 'raises an error when the rule has multiple top-level expressions' do
        expect {
          described_class.parse("close('day', 1) > 100\nclose('day', 0) > open('day', 0)")
        }.to raise_error(RuntimeError, /single expression/)
      end

      it 'raises an error for assignment inside an expression' do
        expect {
          described_class.parse("(x = close('day', 1)) > 100")
        }.to raise_error(RuntimeError, /not allowed inside expressions/)
      end

      it 'allows assignment inside an if branch' do
        rule = "if ltp() > close('day', 1)\n  threshold = close('day', 1) * 1.02\n  ltp() > threshold\nend"
        result = described_class.parse(rule)

        expect(result[:type]).to eq(:if)
        expect(result[:true_branch][:op]).to eq('>')
        expect(result[:true_branch][:left][:fn]).to eq('ltp')
        expect(result[:true_branch][:right][:op]).to eq('*')
        expect(result[:true_branch][:right][:left][:fn]).to eq('close')
      end

      it 'allows assignment inside an else branch' do
        rule = "if ltp() > close('day', 1)\n  ltp() > 100\nelse\n  floor = close('day', 1) * 0.98\n  ltp() < floor\nend"
        result = described_class.parse(rule)

        expect(result[:false_branch][:op]).to eq('<')
        expect(result[:false_branch][:right][:op]).to eq('*')
        expect(result[:false_branch][:right][:left][:fn]).to eq('close')
      end

      it 'raises an error when an if body ends with an assignment' do
        expect {
          described_class.parse("if ltp() > 100\n  threshold = close('day', 1)\nend")
        }.to raise_error(RuntimeError, /must end with a boolean expression, not an assignment/)
      end

      it 'raises an error when referencing a variable assigned in the true-branch from the false-branch' do
        rule = "if ltp() > close('day', 1)\n  x = close('day', 1) * 1.02\n  ltp() > x\nelse\n  ltp() < x\nend"
        expect {
          described_class.parse(rule)
        }.to raise_error(RuntimeError, /Undefined variable: 'x'/)
      end

      it 'allows the same variable name to be assigned independently in each branch' do
        rule = "if ltp() > close('day', 1)\n  threshold = close('day', 1) * 1.02\n  ltp() > threshold\nelse\n  threshold = close('day', 1) * 0.98\n  ltp() < threshold\nend"
        result = described_class.parse(rule)

        expect(result[:true_branch][:right][:right]).to eq(1.02)
        expect(result[:false_branch][:right][:right]).to eq(0.98)
      end

      it 'allows top-level variables to be referenced inside branches' do
        rule = "pc = close('day', 1)\nif ltp() > pc\n  ltp() > pc * 1.02\nelse\n  ltp() < pc * 0.98\nend"
        result = described_class.parse(rule)

        expect(result[:condition][:right][:fn]).to eq('close')
        expect(result[:true_branch][:right][:left][:fn]).to eq('close')
        expect(result[:false_branch][:right][:left][:fn]).to eq('close')
      end
    end
  end
end
