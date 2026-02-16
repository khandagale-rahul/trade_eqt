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
          left: { fn: 'open', parameters: [ '5min', 0 ] },
          right: 200
        }

        result = described_class.call(ast)

        expect(result[:left][:key]).to eq([ 'open', '5min', 0 ])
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
  end
end
