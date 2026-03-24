require 'rails_helper'

RSpec.describe TradingEngine::Rules::Executor do
  let(:instrument) { create(:instrument) }
  let(:candle) { { "open" => 100.0, "high" => 120.0, "low" => 90.0, "close" => 110.0 } }
  let(:data) { { 'day' => [ candle ] } }

  describe '.call' do
    context 'with comparison operators' do
      it 'evaluates greater than correctly' do
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 100,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end

      it 'evaluates less than correctly' do
        plan = {
          type: :binary,
          op: '<',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 100,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be false
      end

      it 'evaluates greater than or equal correctly' do
        plan = {
          type: :binary,
          op: '>=',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 110,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end

      it 'evaluates less than or equal correctly' do
        plan = {
          type: :binary,
          op: '<=',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 110,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end

      it 'evaluates equality correctly' do
        plan = {
          type: :binary,
          op: '==',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 110,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end

      it 'evaluates inequality correctly' do
        plan = {
          type: :binary,
          op: '!=',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 100,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end
    end

    context 'with logical operators' do
      it 'evaluates AND operator correctly' do
        plan = {
          type: :binary,
          op: '&&',
          left: {
            type: :binary,
            op: '>',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 100
          },
          right: {
            type: :binary,
            op: '<',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 120
          },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end

      it 'evaluates OR operator correctly' do
        plan = {
          type: :binary,
          op: '||',
          left: {
            type: :binary,
            op: '>',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 200
          },
          right: {
            type: :binary,
            op: '<',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 120
          },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end

      it 'short-circuits AND operator when left is false' do
        # Left side is false, so right side should not be evaluated
        # If right side were evaluated, it would cause an error due to missing interval
        plan = {
          type: :binary,
          op: '&&',
          left: {
            type: :binary,
            op: '>',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 200
          },
          right: {
            type: :indicator,
            name: 'close',
            parameters: [ 'nonexistent', 0 ],
            key: [ 'close', 'nonexistent', 0 ]
          },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be false
      end

      it 'short-circuits OR operator when left is true' do
        # Left side is true, so right side should not be evaluated
        # If right side were evaluated, it would cause an error due to missing interval
        plan = {
          type: :binary,
          op: '||',
          left: {
            type: :binary,
            op: '>',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 100
          },
          right: {
            type: :indicator,
            name: 'close',
            parameters: [ 'nonexistent', 0 ],
            key: [ 'close', 'nonexistent', 0 ]
          },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end
    end

    context 'with indicator comparisons' do
      it 'compares two indicators' do
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: { type: :indicator, name: 'open', parameters: [ 'day', 0 ], key: [ 'open', 'day', 0 ] },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end
    end

    context 'with integer literals' do
      it 'handles integer values directly' do
        plan = {
          type: :binary,
          op: '==',
          left: 100,
          right: 100,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end
    end

    context 'with float literals' do
      it 'handles float values directly' do
        plan = {
          type: :binary,
          op: '==',
          left: 100.5,
          right: 100.5,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true
      end
    end

    context 'with arithmetic operators' do
      it 'evaluates addition correctly' do
        plan = {
          type: :binary,
          op: '>',
          left: {
            type: :binary,
            op: '+',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 10
          },
          right: 100,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true # 110 + 10 = 120 > 100
      end

      it 'evaluates subtraction correctly' do
        plan = {
          type: :binary,
          op: '<',
          left: {
            type: :binary,
            op: '-',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 20
          },
          right: 100,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true # 110 - 20 = 90 < 100
      end

      it 'evaluates multiplication correctly' do
        plan = {
          type: :binary,
          op: '>',
          left: {
            type: :binary,
            op: '*',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 2
          },
          right: 200,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true # 110 * 2 = 220 > 200
      end

      it 'evaluates division correctly' do
        plan = {
          type: :binary,
          op: '==',
          left: {
            type: :binary,
            op: '/',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 2
          },
          right: 55,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true # 110 / 2 = 55 == 55
      end

      it 'evaluates modulo correctly' do
        plan = {
          type: :binary,
          op: '==',
          left: {
            type: :binary,
            op: '%',
            left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
            right: 100
          },
          right: 10,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be true # 110 % 100 = 10 == 10
      end
    end

    context 'with nil operands' do
      it 'returns false when left operand is nil' do
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'ltp', parameters: [], key: [ 'ltp' ] },
          right: 100,
          dependencies: {}
        }

        allow_any_instance_of(TradingEngine::TechnicalIndicators::Ltp)
          .to receive(:value).and_return(nil)

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be false
      end

      it 'returns false when right operand is nil' do
        plan = {
          type: :binary,
          op: '<',
          left: 100,
          right: { type: :indicator, name: 'ltp', parameters: [], key: [ 'ltp' ] },
          dependencies: {}
        }

        allow_any_instance_of(TradingEngine::TechnicalIndicators::Ltp)
          .to receive(:value).and_return(nil)

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)

        expect(result).to be false
      end

      it 'does not report nil operands to Sentry' do
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'ltp', parameters: [], key: [ 'ltp' ] },
          right: 100,
          dependencies: {}
        }

        allow_any_instance_of(TradingEngine::TechnicalIndicators::Ltp)
          .to receive(:value).and_return(nil)

        expect(Sentry).not_to receive(:capture_exception)

        described_class.call(plan: plan, instrument_id: instrument.id, data: data)
      end
    end

    context 'with if/elsif/else (conditional nodes)' do
      let(:close_indicator) { { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] } }

      it 'evaluates true_branch when condition is true' do
        plan = {
          type: :conditional,
          condition: { type: :binary, op: '>', left: close_indicator, right: 100 },
          true_branch: { type: :binary, op: '>', left: close_indicator, right: 50 },
          false_branch: { type: :binary, op: '>', left: close_indicator, right: 200 },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)
        expect(result).to be true  # close=110 > 100 → true branch: 110 > 50 = true
      end

      it 'evaluates false_branch when condition is false' do
        plan = {
          type: :conditional,
          condition: { type: :binary, op: '>', left: close_indicator, right: 200 },
          true_branch: { type: :binary, op: '>', left: close_indicator, right: 50 },
          false_branch: { type: :binary, op: '<', left: close_indicator, right: 50 },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)
        expect(result).to be false  # close=110 > 200 → false; false branch: 110 < 50 = false
      end

      it 'returns false when condition is false and no false_branch' do
        plan = {
          type: :conditional,
          condition: { type: :binary, op: '>', left: close_indicator, right: 200 },
          true_branch: { type: :binary, op: '>', left: close_indicator, right: 50 },
          false_branch: nil,
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)
        expect(result).to be false
      end

      it 'evaluates nested conditionals (elsif chain) correctly' do
        # close = 110 > 100 but not > 200, so second branch is taken
        plan = {
          type: :conditional,
          condition: { type: :binary, op: '>', left: close_indicator, right: 200 },
          true_branch: { type: :binary, op: '==', left: close_indicator, right: 1 },
          false_branch: {
            type: :conditional,
            condition: { type: :binary, op: '>', left: close_indicator, right: 100 },
            true_branch: { type: :binary, op: '>', left: close_indicator, right: 50 },
            false_branch: { type: :binary, op: '==', left: close_indicator, right: 1 }
          },
          dependencies: {}
        }

        result = described_class.call(plan: plan, instrument_id: instrument.id, data: data)
        expect(result).to be true  # reaches second branch: close=110 > 50 = true
      end
    end

    context 'with external context' do
      it 'passes context through to indicators' do
        entry_prices = { instrument.id => 95.0 }
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'entry_price', parameters: [], key: [ 'entry_price' ] },
          right: 90,
          dependencies: {}
        }

        result = described_class.call(
          plan: plan,
          instrument_id: instrument.id,
          data: data,
          context: { entry_prices: entry_prices }
        )

        expect(result).to be true # entry_price = 95.0 > 90
      end

      it 'returns false when entry_price not in context' do
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'entry_price', parameters: [], key: [ 'entry_price' ] },
          right: 90,
          dependencies: {}
        }

        result = described_class.call(
          plan: plan,
          instrument_id: instrument.id,
          data: data,
          context: { entry_prices: {} }
        )

        expect(result).to be false # nil > 90 → false (nil-safe)
      end

      it 'does not overwrite indicator_cache with external context' do
        plan = {
          type: :binary,
          op: '>',
          left: { type: :indicator, name: 'close', parameters: [ 'day', 0 ], key: [ 'close', 'day', 0 ] },
          right: 100,
          dependencies: {}
        }

        result = described_class.call(
          plan: plan,
          instrument_id: instrument.id,
          data: data,
          context: { some_key: 'value' }
        )

        expect(result).to be true # works normally with extra context keys
      end
    end

    context 'with invalid operators' do
      it 'raises SecurityError for unknown operators' do
        plan = {
          type: :binary,
          op: 'invalid_op',
          left: 100,
          right: 100,
          dependencies: {}
        }

        expect {
          described_class.call(plan: plan, instrument_id: instrument.id, data: data)
        }.to raise_error(SecurityError, /Invalid operator/)
      end
    end
  end
end
