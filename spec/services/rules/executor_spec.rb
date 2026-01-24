require 'rails_helper'

RSpec.describe Rules::Executor do
  let(:instrument) { create(:instrument) }
  let(:candle) { double('candle', open: 100.0, high: 120.0, low: 90.0, close: 110.0) }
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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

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

        result = described_class.call(plan: plan, instrument: instrument, data: data)

        expect(result).to be true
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
          described_class.call(plan: plan, instrument: instrument, data: data)
        }.to raise_error(SecurityError, /Invalid operator/)
      end
    end
  end
end
