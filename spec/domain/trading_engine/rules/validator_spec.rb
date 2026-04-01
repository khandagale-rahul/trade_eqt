require 'rails_helper'

RSpec.describe TradingEngine::Rules::Validator do
  describe '.call' do
    context 'with valid AST' do
      it 'returns true for valid comparison expression' do
        ast = {
          op: '>',
          left: { fn: 'close', parameters: [ 'day', 1 ] },
          right: 100
        }

        expect(described_class.call(ast)).to be true
      end

      it 'validates all allowed comparison operators' do
        %w[< > <= >= == != * / + - %].each do |operator|
          ast = {
            op: operator,
            left: { fn: 'close', parameters: [ 'day', 1 ] },
            right: 100
          }

          expect(described_class.call(ast)).to be true
        end
      end

      it 'validates logical operators' do
        %w[&& ||].each do |operator|
          ast = {
            op: operator,
            left: {
              op: '>',
              left: { fn: 'close', parameters: [ 'day', 1 ] },
              right: 100
            },
            right: {
              op: '<',
              left: { fn: 'open', parameters: [ 'day', 1 ] },
              right: 200
            }
          }

          expect(described_class.call(ast)).to be true
        end
      end

      it 'validates nested binary expressions' do
        ast = {
          op: '&&',
          left: {
            op: '>',
            left: { fn: 'close', parameters: [ 'day', 1 ] },
            right: 100
          },
          right: {
            op: '||',
            left: {
              op: '<',
              left: { fn: 'open', parameters: [ 'day', 0 ] },
              right: 50
            },
            right: {
              op: '>=',
              left: { fn: 'high', parameters: [ 'day', 2 ] },
              right: 150
            }
          }
        }

        expect(described_class.call(ast)).to be true
      end

      it 'validates numeric operands' do
        ast = {
          op: '==',
          left: { fn: 'close', parameters: [ 'day', 0 ] },
          right: 500
        }

        expect(described_class.call(ast)).to be true
      end
    end

    context 'with invalid AST' do
      it 'raises error when root is not a comparison expression' do
        ast = { fn: 'close', parameters: [ 'day', 1 ] }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Rule must be a comparison expression/
        )
      end

      it 'raises error for non-hash root' do
        expect { described_class.call(100) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Rule must be a comparison expression/
        )
      end

      it 'raises error for disallowed operators' do
        ast = {
          op: '^',
          left: { fn: 'close', parameters: [ 'day', 1 ] },
          right: 100
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Operator '\^' is not allowed/
        )
      end

      it 'raises error for unsupported functions' do
        ast = {
          op: '>',
          left: { fn: 'unknown_function', parameters: [ 'day', 1 ] },
          right: 100
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Function 'unknown_function\(\)' is not supported/
        )
      end

      it 'raises error for wrong number of arguments' do
        ast = {
          op: '>',
          left: { fn: 'close', parameters: [] },
          right: 100
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Wrong number of arguments for 'close\(\)'/
        )
      end

      it 'raises error for invalid operand types' do
        ast = {
          op: '>',
          left: 'invalid_string',
          right: 100
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Invalid operand/
        )
      end

      it 'raises error for invalid interval' do
        ast = {
          op: '>',
          left: { fn: 'close', parameters: [ 'invalid', 1 ] },
          right: 100
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Invalid interval 'invalid' for 'close\(\)'/
        )
      end
    end

    context 'with if/elsif/else' do
      it 'validates a simple if/end expression' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 90 },
          false_branch: nil
        }

        expect(described_class.call(ast)).to be true
      end

      it 'validates an if/else expression' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'day', 1 ] }, right: 90 },
          false_branch: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 50 }
        }

        expect(described_class.call(ast)).to be true
      end

      it 'validates nested if (elsif chain)' do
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

        expect(described_class.call(ast)).to be true
      end

      it 'raises error when condition uses unsupported function' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'bad_fn', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 90 },
          false_branch: nil
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Function 'bad_fn\(\)' is not supported/
        )
      end

      it 'raises error when condition is arithmetic rather than boolean' do
        ast = {
          type: :if,
          condition: { op: '+', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 90 },
          false_branch: nil
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /if condition must be a comparison or logical expression/
        )
      end

      it 'raises error when condition is a plain function (not a comparison)' do
        ast = {
          type: :if,
          condition: { fn: 'ltp', parameters: [] },
          true_branch: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 90 },
          false_branch: nil
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /if condition must be a comparison or logical expression/
        )
      end

      it 'raises error when true_branch uses invalid interval' do
        ast = {
          type: :if,
          condition: { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 },
          true_branch: { op: '>', left: { fn: 'close', parameters: [ 'bad', 1 ] }, right: 90 },
          false_branch: nil
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Invalid interval 'bad' for 'close\(\)'/
        )
      end
    end

    context 'with rule_type restriction (ALLOWED_RULE_TYPES)' do
      let(:entry_price_ast) do
        {
          op: '>',
          left: { fn: 'entry_price', parameters: [] },
          right: 100
        }
      end

      it 'allows entry_price() when rule_type is :exit' do
        expect(described_class.call(entry_price_ast, rule_type: :exit)).to be true
      end

      it 'raises error when entry_price() is used with rule_type :entry' do
        expect { described_class.call(entry_price_ast, rule_type: :entry) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /only allowed in exit rules/
        )
      end

      it 'raises error when entry_price() is used with rule_type nil (strict enforcement)' do
        expect { described_class.call(entry_price_ast, rule_type: nil) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /only allowed in exit rules/
        )
      end

      it 'does not restrict ltp() regardless of rule_type' do
        ast = { op: '>', left: { fn: 'ltp', parameters: [] }, right: 100 }

        expect(described_class.call(ast, rule_type: nil)).to be true
        expect(described_class.call(ast, rule_type: :entry)).to be true
        expect(described_class.call(ast, rule_type: :exit)).to be true
      end
    end

    context 'with dynamic registry lookup' do
      it 'uses the live Registry — stays correct after Registry.reload!' do
        TradingEngine::TechnicalIndicators::Registry.reload!

        ast = {
          op: '>',
          left: { fn: 'close', parameters: [ 'day', 1 ] },
          right: 100
        }

        expect(described_class.call(ast)).to be true
      end

      it 'rejects functions not in the Registry regardless of when validation runs' do
        ast = {
          op: '>',
          left: { fn: 'phantom_fn', parameters: [] },
          right: 100
        }

        expect { described_class.call(ast) }.to raise_error(
          TradingEngine::Rules::ValidationError,
          /Function 'phantom_fn\(\)' is not supported/
        )
      end
    end

    context 'with interval validation' do
      %w[day 5minute 15minute].each do |interval|
        it "accepts '#{interval}' as a valid interval" do
          ast = {
            op: '>',
            left: { fn: 'close', parameters: [ interval, 1 ] },
            right: 100
          }

          expect(described_class.call(ast)).to be true
        end
      end

      %w[close open high low].each do |fn|
        it "validates interval for #{fn}" do
          ast = {
            op: '>',
            left: { fn: fn, parameters: [ 'bad_interval', 0 ] },
            right: 100
          }

          expect { described_class.call(ast) }.to raise_error(
            TradingEngine::Rules::ValidationError,
            /Invalid interval 'bad_interval' for '#{fn}\(\)'/
          )
        end
      end

      it 'does not validate interval for functions without interval parameter' do
        ast = {
          op: '>',
          left: { fn: 'ltp', parameters: [] },
          right: 100
        }

        expect(described_class.call(ast)).to be true
      end
    end
  end
end
