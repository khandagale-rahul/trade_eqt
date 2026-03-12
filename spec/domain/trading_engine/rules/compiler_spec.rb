require 'rails_helper'

RSpec.describe TradingEngine::Rules::Compiler do
  describe '.call' do
    context 'with simple comparison' do
      it 'compiles a parsed AST into an executable plan' do
        ast = {
          op: '>',
          left: { fn: 'close', parameters: [ 'day', 1 ] },
          right: 100
        }

        result = described_class.call(ast)

        expect(result[:type]).to eq(:binary)
        expect(result[:op]).to eq('>')
        expect(result[:left][:type]).to eq(:indicator)
        expect(result[:left][:name]).to eq('close')
        expect(result[:left][:parameters]).to eq([ 'day', 1 ])
        expect(result[:right]).to eq(100)
      end
    end

    context 'with indicator nodes' do
      it 'sets the key for indicator lookups' do
        ast = {
          op: '<',
          left: { fn: 'open', parameters: [ '5minute', 0 ] },
          right: 200
        }

        result = described_class.call(ast)

        expect(result[:left][:key]).to eq([ 'open', '5minute', 0 ])
      end
    end

    context 'with dependencies tracking' do
      it 'registers dependencies for indicator functions' do
        ast = {
          op: '>',
          left: { fn: 'close', parameters: [ 'day', 1 ] },
          right: { fn: 'open', parameters: [ 'day', 1 ] }
        }

        result = described_class.call(ast)

        expect(result[:dependencies]).to include([ 'close', 'day' ] => 1)
        expect(result[:dependencies]).to include([ 'open', 'day' ] => 1)
      end

      it 'tracks maximum offset for same interval' do
        ast = {
          op: '&&',
          left: {
            op: '>',
            left: { fn: 'close', parameters: [ 'day', 1 ] },
            right: 100
          },
          right: {
            op: '<',
            left: { fn: 'close', parameters: [ 'day', 5 ] },
            right: 200
          }
        }

        result = described_class.call(ast)

        expect(result[:dependencies][[ 'close', 'day' ]]).to eq(5)
      end
    end

    context 'with logical operators' do
      it 'compiles AND expressions' do
        ast = {
          op: '&&',
          left: {
            op: '>',
            left: { fn: 'close', parameters: [ 'day', 1 ] },
            right: 100
          },
          right: {
            op: '<',
            left: { fn: 'open', parameters: [ 'day', 1 ] },
            right: 150
          }
        }

        result = described_class.call(ast)

        expect(result[:type]).to eq(:binary)
        expect(result[:op]).to eq('&&')
        expect(result[:left][:type]).to eq(:binary)
        expect(result[:right][:type]).to eq(:binary)
      end
    end

    context 'with integer literals' do
      it 'preserves integer values' do
        ast = {
          op: '==',
          left: { fn: 'close', parameters: [ 'day', 0 ] },
          right: 500
        }

        result = described_class.call(ast)

        expect(result[:right]).to eq(500)
      end
    end

    context 'with float literals' do
      it 'preserves float values' do
        ast = {
          op: '==',
          left: { fn: 'close', parameters: [ 'day', 0 ] },
          right: 100.5
        }

        result = described_class.call(ast)

        expect(result[:right]).to eq(100.5)
      end
    end

    context 'with empty parameters' do
      it 'sets default dependency for functions with no parameters' do
        ast = {
          op: '>',
          left: { fn: 'ltp', parameters: [] },
          right: 100
        }

        result = described_class.call(ast)

        expect(result[:dependencies]).to include([ 'close', 'day' ] => 1)
      end
    end

    context 'with if/elsif/else' do
      it 'compiles a simple if/end to a conditional node' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 90 },
          false_branch: nil
        }

        result = described_class.call(ast)

        expect(result[:type]).to eq(:conditional)
        expect(result[:condition][:type]).to eq(:binary)
        expect(result[:condition][:op]).to eq('>')
        expect(result[:true_branch][:type]).to eq(:binary)
        expect(result[:false_branch]).to be_nil
      end

      it 'compiles if/else to conditional with false_branch' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 90 },
          false_branch: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 50 }
        }

        result = described_class.call(ast)

        expect(result[:type]).to eq(:conditional)
        expect(result[:false_branch][:type]).to eq(:binary)
        expect(result[:false_branch][:op]).to eq('>')
      end

      it 'compiles nested if (elsif chain) as nested conditionals' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 200 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 190 },
          false_branch: {
            type: :if,
            condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
            true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 90 },
            false_branch: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 50 }
          }
        }

        result = described_class.call(ast)

        expect(result[:type]).to eq(:conditional)
        expect(result[:false_branch][:type]).to eq(:conditional)
        expect(result[:false_branch][:false_branch][:type]).to eq(:binary)
      end

      it 'tracks dependencies from all branches' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 90 },
          false_branch: { op: '>', left: { fn: 'open', parameters: [ 'day', 2 ] }, right: 80 }
        }

        result = described_class.call(ast)

        expect(result[:dependencies]).to include([ 'close', 'day' ] => 1)
        expect(result[:dependencies]).to include([ 'open', 'day' ] => 2)
      end
    end

    context 'with dependency minimum of 1' do
      it 'ensures minimum dependency offset of 1' do
        ast = {
          op: '>',
          left: { fn: 'close', parameters: [ 'day', 0 ] },
          right: 100
        }

        result = described_class.call(ast)

        expect(result[:dependencies][[ 'close', 'day' ]]).to eq(1)
      end
    end

    context 'with SMA indicator' do
      it 'registers dependency for period candles (max_offset = period - 1)' do
        ast = {
          op: '>',
          left: { fn: 'sma', parameters: [ 'day', 20 ] },
          right: 100
        }

        result = described_class.call(ast)

        expect(result[:dependencies][[ 'sma', 'day' ]]).to eq(19)
      end

      it 'tracks the maximum period across multiple SMA calls on the same interval' do
        ast = {
          op: '>',
          left: { fn: 'sma', parameters: [ 'day', 20 ] },
          right: { fn: 'sma', parameters: [ 'day', 50 ] }
        }

        result = described_class.call(ast)

        expect(result[:dependencies][[ 'sma', 'day' ]]).to eq(49)
      end
    end

    context 'with EMA indicator' do
      it 'registers dependency for 2x period candles for warm-up (max_offset = period * 2 - 1)' do
        ast = {
          op: '>',
          left: { fn: 'ema', parameters: [ 'day', 9 ] },
          right: 100
        }

        result = described_class.call(ast)

        expect(result[:dependencies][[ 'ema', 'day' ]]).to eq(17)
      end

      it 'tracks the maximum period across multiple EMA calls on the same interval' do
        ast = {
          op: '>',
          left: { fn: 'ema', parameters: [ 'day', 9 ] },
          right: { fn: 'ema', parameters: [ 'day', 21 ] }
        }

        result = described_class.call(ast)

        expect(result[:dependencies][[ 'ema', 'day' ]]).to eq(41)
      end
    end
  end
end
