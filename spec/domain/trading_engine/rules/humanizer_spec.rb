require 'rails_helper'

RSpec.describe TradingEngine::Rules::Humanizer do
  def humanize(rule)
    ast = TradingEngine::Rules::Parser.parse(rule)
    described_class.call(ast)
  end

  describe '.call' do
    context 'with a single comparison' do
      it 'returns a one-element array with a string' do
        expect(humanize("ltp() > 100")).to eq([ "LTP is greater than 100" ])
      end

      it 'humanizes current_time <= parse_time' do
        expect(humanize("current_time() <= parse_time(14, 45)")).to eq([ "Current Time is at most 14:45" ])
      end

      it 'humanizes day close at offset 0 as Today\'s' do
        expect(humanize("close('day', 0) > 100")).to eq([ "Today's Day Close is greater than 100" ])
      end

      it 'humanizes offset 1 as Previous' do
        expect(humanize("close('day', 1) > 100")).to eq([ "Previous Day Close is greater than 100" ])
      end

      it 'humanizes offset 2+ as N interval ago' do
        expect(humanize("close('day', 2) > 100")).to eq([ "2 days ago Day Close is greater than 100" ])
      end

      it 'humanizes 5minute interval at offset 0 as Current' do
        expect(humanize("open('5minute', 0) > 100")).to eq([ "Current 5-minute Open is greater than 100" ])
      end

      it 'handles all comparison operators' do
        expect(humanize("ltp() < 100")).to  eq([ "LTP is less than 100" ])
        expect(humanize("ltp() >= 100")).to eq([ "LTP is at least 100" ])
        expect(humanize("ltp() <= 100")).to eq([ "LTP is at most 100" ])
        expect(humanize("ltp() == 100")).to eq([ "LTP equals 100" ])
        expect(humanize("ltp() != 100")).to eq([ "LTP is not equal to 100" ])
      end
    end

    context 'with arithmetic on the right-hand side' do
      it 'humanizes multiplication' do
        expect(humanize("ltp() > (close('day', 1) * 1.02)")).to eq(
          [ "LTP is greater than Previous Day Close × 1.02" ]
        )
      end

      it 'humanizes addition' do
        expect(humanize("ltp() > (close('day', 1) + 5)")).to eq(
          [ "LTP is greater than Previous Day Close + 5" ]
        )
      end
    end

    context 'with && only (flat all-must-match)' do
      it 'returns one string per condition' do
        result = humanize("ltp() > 100 && close('day', 1) < 200")
        expect(result).to eq([
          "LTP is greater than 100",
          "Previous Day Close is less than 200"
        ])
      end

      it 'handles three chained && conditions' do
        result = humanize("current_time() <= parse_time(14, 45) && close('day', 1) < 200 && ltp() > 100")
        expect(result).to eq([
          "Current Time is at most 14:45",
          "Previous Day Close is less than 200",
          "LTP is greater than 100"
        ])
      end
    end

    context 'with a top-level || inside &&' do
      it 'wraps the || group in { any: [...] }' do
        result = humanize("close('day', 1) < 200 && (ltp() > 100 || ltp() < 50)")
        expect(result).to eq([
          "Previous Day Close is less than 200",
          { any: [ "LTP is greater than 100", "LTP is less than 50" ] }
        ])
      end
    end

    context 'with nested && inside ||  (expression1 || (expression2 && expression3))' do
      it 'wraps the && subgroup in { all: [...] } inside the any' do
        result = humanize(
          "current_time() <= parse_time(14, 45) && " \
          "(ltp() > 100 || (close('day', 1) < 200 && open('day', 1) > 50))"
        )
        expect(result).to eq([
          "Current Time is at most 14:45",
          { any: [
            "LTP is greater than 100",
            { all: [
              "Previous Day Close is less than 200",
              "Previous Day Open is greater than 50"
            ] }
          ] }
        ])
      end
    end

    context 'with if/elsif/else' do
      it 'humanizes a simple if/end as a conditional hash' do
        result = humanize("if ltp() > 100\n  ltp() > 50\nend")

        expect(result).to eq([
          { if: "LTP is greater than 100", then: "LTP is greater than 50" }
        ])
      end

      it 'humanizes if/else/end with an else key' do
        result = humanize("if ltp() > 100\n  ltp() > 90\nelse\n  ltp() < 50\nend")

        expect(result).to eq([
          {
            if: "LTP is greater than 100",
            then: "LTP is greater than 90",
            else: "LTP is less than 50"
          }
        ])
      end

      it 'humanizes if/elsif/else as nested conditional hashes' do
        rule = "if ltp() > 200\n  ltp() > 190\nelsif ltp() > 100\n  ltp() > 90\nelse\n  ltp() > 50\nend"
        result = humanize(rule)

        expect(result).to eq([
          {
            if: "LTP is greater than 200",
            then: "LTP is greater than 190",
            else: {
              if: "LTP is greater than 100",
              then: "LTP is greater than 90",
              else: "LTP is greater than 50"
            }
          }
        ])
      end

      it 'humanizes arithmetic in the condition and branches' do
        rule = "if ltp() > close('day', 1) * 1.02\n  ltp() > close('day', 1) * 1.05\nend"
        result = humanize(rule)

        expect(result).to eq([
          {
            if: "LTP is greater than Previous Day Close × 1.02",
            then: "LTP is greater than Previous Day Close × 1.05"
          }
        ])
      end
    end

    context 'with blank or invalid input via humanize_rule helper' do
      let(:helper) { Class.new { include RulesHelper }.new }

      it 'returns empty array for blank string' do
        expect(helper.humanize_rule("")).to eq([])
        expect(helper.humanize_rule(nil)).to eq([])
      end

      it 'returns empty array for invalid rule' do
        expect(helper.humanize_rule("not valid ruby!!!")).to eq([])
      end
    end
  end
end
