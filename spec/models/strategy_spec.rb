require 'rails_helper'

RSpec.describe Strategy, type: :model do
  describe 'associations' do
    it { should belong_to(:user) }
    it { should belong_to(:screener).optional }
    it { should have_one(:todays_execution).class_name('Strategies::Execution') }
    it { should have_many(:executions).class_name('Strategies::Execution').dependent(:destroy) }
    it { should accept_nested_attributes_for(:pre_rule_execution) }
  end

  describe 'state machine' do
    let(:strategy) { create(:strategy, :custom, user: create(:user)) }

    it 'has draft as initial state' do
      expect(strategy.status).to eq('draft')
    end

    describe 'go_simulation event' do
      it 'transitions from draft to simulation' do
        strategy.go_simulation
        expect(strategy.status).to eq('simulation')
      end

      it 'transitions from inactive to simulation' do
        strategy.update(status: :inactive)
        strategy.go_simulation
        expect(strategy.status).to eq('simulation')
      end

      it 'transitions from live to simulation' do
        strategy.update(status: :live)
        strategy.go_simulation
        expect(strategy.status).to eq('simulation')
      end
    end

    describe 'go_live event' do
      it 'transitions from draft to live' do
        strategy.go_live
        expect(strategy.status).to eq('live')
      end

      it 'transitions from inactive to live' do
        strategy.update(status: :inactive)
        strategy.go_live
        expect(strategy.status).to eq('live')
      end

      it 'transitions from simulation to live' do
        strategy.update(status: :simulation)
        strategy.go_live
        expect(strategy.status).to eq('live')
      end
    end

    describe 'deactivate event' do
      it 'transitions from simulation to inactive' do
        strategy.update(status: :simulation)
        strategy.deactivate
        expect(strategy.status).to eq('inactive')
      end

      it 'transitions from live to inactive' do
        strategy.update(status: :live)
        strategy.deactivate
        expect(strategy.status).to eq('inactive')
      end
    end
  end

  describe 'validations' do
    context 'when screener_based' do
      let(:strategy) { build(:strategy, :screener_based, user: create(:user)) }

      it { expect(strategy).to validate_presence_of(:screener_id) }
      it { expect(strategy).to validate_presence_of(:run_screener_at) }
    end

    context 'when custom' do
      let(:strategy) { build(:strategy, pre_scan_type: 'custom', user: create(:user)) }

      it 'validates presence of pre_rule_execution' do
        expect(strategy).to validate_presence_of(:pre_rule_execution)
      end
    end

    context 'when in active mode (simulation or live)' do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }

      it 'requires api_configuration' do
        strategy = build(:strategy, :custom, user: user, status: :simulation,
                         quantity_mode: :fixed, quantity: 1, entry_order_type: :market, exit_order_type: :sl_m, product_type: :intraday)
        strategy.api_configuration = nil
        expect(strategy).not_to be_valid
        expect(strategy.errors[:api_configuration]).to include("can't be blank")
      end

      it 'requires entry_order_type' do
        strategy = build(:strategy, :custom, :live, user: user, entry_order_type: nil)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:entry_order_type]).to include("can't be blank")
      end

      it 'requires exit_order_type' do
        strategy = build(:strategy, :custom, :live, user: user, exit_order_type: nil)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:exit_order_type]).to include("can't be blank")
      end

      it 'requires product_type' do
        strategy = build(:strategy, :custom, :simulation, user: user, product_type: nil)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:product_type]).to include("can't be blank")
      end

      context 'quantity_mode: fixed' do
        it 'requires quantity' do
          strategy = build(:strategy, :custom, :live, user: user, quantity_mode: :fixed, quantity: nil)
          expect(strategy).not_to be_valid
          expect(strategy.errors[:quantity]).to include("can't be blank")
        end

        it 'requires quantity to be greater than 0' do
          strategy = build(:strategy, :custom, :live, user: user, quantity_mode: :fixed, quantity: 0)
          expect(strategy).not_to be_valid
          expect(strategy.errors[:quantity]).to include("must be greater than 0")
        end

        it 'requires quantity to be an integer' do
          strategy = build(:strategy, :custom, :simulation, user: user, quantity_mode: :fixed, quantity: 1.5)
          expect(strategy).not_to be_valid
          expect(strategy.errors[:quantity]).to include("must be an integer")
        end

        it 'does not require max_margin_per_order' do
          strategy = build(:strategy, :custom, :live, user: user, api_configuration: api_config,
                           quantity_mode: :fixed, quantity: 5, max_margin_per_order: nil)
          expect(strategy).to be_valid
        end
      end

      context 'quantity_mode: margin_based' do
        it 'requires max_margin_per_order' do
          strategy = build(:strategy, :custom, :live, user: user,
                           quantity_mode: :margin_based, quantity: nil, max_margin_per_order: nil)
          expect(strategy).not_to be_valid
          expect(strategy.errors[:max_margin_per_order]).to include("can't be blank")
        end

        it 'does not require quantity' do
          strategy = build(:strategy, :custom, :live, user: user, api_configuration: api_config,
                           quantity_mode: :margin_based, quantity: nil, max_margin_per_order: 5000)
          expect(strategy).to be_valid
        end
      end

      context 'quantity_mode: margin_capped' do
        it 'requires quantity' do
          strategy = build(:strategy, :custom, :live, user: user,
                           quantity_mode: :margin_capped, quantity: nil, max_margin_per_order: 5000)
          expect(strategy).not_to be_valid
          expect(strategy.errors[:quantity]).to include("can't be blank")
        end

        it 'requires max_margin_per_order' do
          strategy = build(:strategy, :custom, :live, user: user,
                           quantity_mode: :margin_capped, quantity: 5, max_margin_per_order: nil)
          expect(strategy).not_to be_valid
          expect(strategy.errors[:max_margin_per_order]).to include("can't be blank")
        end

        it 'is valid with both quantity and max_margin_per_order set' do
          strategy = build(:strategy, :custom, :live, user: user, api_configuration: api_config,
                           quantity_mode: :margin_capped, quantity: 5, max_margin_per_order: 5000)
          expect(strategy).to be_valid
        end
      end
    end

    context 'when in draft (not active mode)' do
      let(:user) { create(:user) }

      it 'does not require api_configuration' do
        strategy = build(:strategy, :custom, user: user)
        strategy.api_configuration = nil
        expect(strategy).to be_valid
      end

      it 'does not require quantity in fixed mode' do
        strategy = build(:strategy, :custom, user: user, quantity_mode: :fixed, quantity: nil)
        expect(strategy).to be_valid
      end

      it 'does not require max_margin_per_order in margin_based mode' do
        strategy = build(:strategy, :custom, user: user, quantity_mode: :margin_based, max_margin_per_order: nil)
        expect(strategy).to be_valid
      end

      it 'does not require entry_order_type' do
        strategy = build(:strategy, :custom, user: user, entry_order_type: nil)
        expect(strategy).to be_valid
      end

      it 'does not require product_type' do
        strategy = build(:strategy, :custom, user: user, product_type: nil)
        expect(strategy).to be_valid
      end
    end

    context 'max_margin_per_order format' do
      let(:user) { create(:user) }

      it 'accepts nil when not required (draft mode)' do
        strategy = build(:strategy, :custom, user: user, max_margin_per_order: nil)
        expect(strategy).to be_valid
      end

      it 'rejects zero' do
        strategy = build(:strategy, :custom, user: user, max_margin_per_order: 0)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:max_margin_per_order]).to be_present
      end

      it 'rejects negative values' do
        strategy = build(:strategy, :custom, user: user, max_margin_per_order: -100)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:max_margin_per_order]).to be_present
      end

      it 'accepts positive decimal values' do
        strategy = build(:strategy, :custom, user: user, max_margin_per_order: 5000.50)
        expect(strategy).to be_valid
      end
    end

    context 'trailing_sl_enabled' do
      let(:user) { create(:user) }

      it 'requires stop_loss_enabled when trailing_sl_enabled is true' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: false, trailing_sl_enabled: true, trail_percentage: 1.0)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:trailing_sl_enabled]).to include("requires Stop Loss to be enabled")
      end

      it 'requires trail_percentage when trailing_sl_enabled is true' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: true, stop_loss_percentage: 2.0,
                         trailing_sl_enabled: true, trail_percentage: nil)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:trail_percentage]).to include("can't be blank")
      end

      it 'rejects trail_percentage below 0.1' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: true, stop_loss_percentage: 2.0,
                         trailing_sl_enabled: true, trail_percentage: 0.05)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:trail_percentage]).to be_present
      end

      it 'rejects trail_percentage above 5.0' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: true, stop_loss_percentage: 2.0,
                         trailing_sl_enabled: true, trail_percentage: 5.1)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:trail_percentage]).to be_present
      end

      it 'accepts trail_percentage at boundary values 0.5 and 5.0' do
        [ 0.5, 5.0 ].each do |pct|
          strategy = build(:strategy, :custom, user: user,
                           stop_loss_enabled: true, stop_loss_percentage: 2.0,
                           trailing_sl_enabled: true, trail_percentage: pct)
          expect(strategy).to be_valid, "expected #{pct}% to be valid"
        end
      end

      it 'does not require trail_percentage when trailing_sl_enabled is false' do
        strategy = build(:strategy, :custom, user: user, trailing_sl_enabled: false, trail_percentage: nil)
        expect(strategy).to be_valid
      end
    end

    context 'trail_step_percentage' do
      let(:user) { create(:user) }

      it 'rejects trail_step_percentage below 0.1' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: true, stop_loss_percentage: 2.0,
                         trailing_sl_enabled: true, trail_percentage: 1.0,
                         trail_step_percentage: 0.09)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:trail_step_percentage]).to be_present
      end

      it 'rejects trail_step_percentage above 5.0' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: true, stop_loss_percentage: 2.0,
                         trailing_sl_enabled: true, trail_percentage: 1.0,
                         trail_step_percentage: 5.1)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:trail_step_percentage]).to be_present
      end

      it 'accepts trail_step_percentage at boundary values 0.1 and 5.0' do
        [ 0.1, 5.0 ].each do |pct|
          strategy = build(:strategy, :custom, user: user,
                           stop_loss_enabled: true, stop_loss_percentage: 2.0,
                           trailing_sl_enabled: true, trail_percentage: 1.0,
                           trail_step_percentage: pct)
          expect(strategy).to be_valid, "expected #{pct}% to be valid"
        end
      end

      it 'accepts nil trail_step_percentage (optional field)' do
        strategy = build(:strategy, :custom, user: user,
                         stop_loss_enabled: true, stop_loss_percentage: 2.0,
                         trailing_sl_enabled: true, trail_percentage: 1.0,
                         trail_step_percentage: nil)
        expect(strategy).to be_valid
      end

      it 'does not validate trail_step_percentage when trailing_sl_enabled is false' do
        strategy = build(:strategy, :custom, user: user,
                         trailing_sl_enabled: false,
                         trail_step_percentage: 0.05)
        expect(strategy).to be_valid
      end
    end

    context 'stop_loss_percentage' do
      let(:user) { create(:user) }

      it 'requires stop_loss_percentage when stop_loss_enabled is true' do
        strategy = build(:strategy, :custom, user: user, stop_loss_enabled: true, stop_loss_percentage: nil)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:stop_loss_percentage]).to include("can't be blank")
      end

      it 'rejects stop_loss_percentage below 0.1' do
        strategy = build(:strategy, :custom, user: user, stop_loss_enabled: true, stop_loss_percentage: 0.05)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:stop_loss_percentage]).to be_present
      end

      it 'rejects stop_loss_percentage above 5.0' do
        strategy = build(:strategy, :custom, user: user, stop_loss_enabled: true, stop_loss_percentage: 5.1)
        expect(strategy).not_to be_valid
        expect(strategy.errors[:stop_loss_percentage]).to be_present
      end

      it 'accepts stop_loss_percentage at boundary values 1.0 and 5.0' do
        [ 1.0, 5.0 ].each do |pct|
          strategy = build(:strategy, :custom, user: user, stop_loss_enabled: true, stop_loss_percentage: pct)
          expect(strategy).to be_valid, "expected #{pct}% to be valid"
        end
      end

      it 'does not require stop_loss_percentage when stop_loss_enabled is false' do
        strategy = build(:strategy, :custom, user: user, stop_loss_enabled: false, stop_loss_percentage: nil)
        expect(strategy).to be_valid
      end
    end
  end

  describe 'daily_max_entry validations' do
    let(:user) { create(:user) }

    it 'rejects daily_max_entry of zero' do
      strategy = build(:strategy, :custom, user: user, daily_max_entry: 0)
      expect(strategy).not_to be_valid
      expect(strategy.errors[:daily_max_entry]).to be_present
    end

    it 'rejects daily_max_entry exceeding the plan daily order limit' do
      strategy = build(:strategy, :custom, user: user, daily_max_entry: 6)
      expect(strategy).not_to be_valid
      expect(strategy.errors[:daily_max_entry]).to include("cannot exceed your plan's daily order limit of 5")
    end

    it 'accepts daily_max_entry equal to the plan daily order limit' do
      strategy = build(:strategy, :custom, user: user, daily_max_entry: 5)
      expect(strategy).to be_valid
    end

    it 'accepts daily_max_entry below the plan daily order limit' do
      strategy = build(:strategy, :custom, user: user, daily_max_entry: 3)
      expect(strategy).to be_valid
    end

    it 'skips plan limit check when plan has unlimited orders' do
      unlimited_plan = instance_double(Plan, unlimited_orders_per_day?: true)
      allow(user).to receive(:current_plan).and_return(unlimited_plan)
      strategy = build(:strategy, :custom, user: user, daily_max_entry: 1000)
      expect(strategy).to be_valid
    end

    it 'only validates when daily_max_entry changes' do
      strategy = create(:strategy, :custom, user: user)
      allow(user).to receive(:current_plan).and_call_original

      strategy.name = "Updated name"
      strategy.save!
      expect(user).not_to have_received(:current_plan)
    end
  end

  describe '#stop_loss_active?' do
    let(:user) { create(:user) }

    it 'returns true when live and stop_loss_enabled' do
      strategy = build(:strategy, :custom, user: user,
                       status: :live, stop_loss_enabled: true, stop_loss_percentage: 2.0)
      expect(strategy.stop_loss_active?).to be true
    end

    it 'returns true when simulation and stop_loss_enabled' do
      strategy = build(:strategy, :custom, user: user,
                       status: :simulation, stop_loss_enabled: true, stop_loss_percentage: 2.0)
      expect(strategy.stop_loss_active?).to be true
    end

    it 'returns false when draft' do
      strategy = build(:strategy, :custom, user: user,
                       status: :draft, stop_loss_enabled: true, stop_loss_percentage: 2.0)
      expect(strategy.stop_loss_active?).to be false
    end

    it 'returns false when inactive' do
      strategy = build(:strategy, :custom, user: user,
                       status: :inactive, stop_loss_enabled: true, stop_loss_percentage: 2.0)
      expect(strategy.stop_loss_active?).to be false
    end

    it 'returns false when stop_loss_enabled is false' do
      strategy = build(:strategy, :custom, user: user,
                       status: :live, stop_loss_enabled: false)
      expect(strategy.stop_loss_active?).to be false
    end
  end

  describe '#trailing_sl_active?' do
    let(:user) { create(:user) }

    it 'returns true when live, stop_loss_enabled, and trailing_sl_enabled' do
      strategy = build(:strategy, :custom, user: user,
                       status: :live,
                       stop_loss_enabled: true, stop_loss_percentage: 2.0,
                       trailing_sl_enabled: true, trail_percentage: 1.0)
      expect(strategy.trailing_sl_active?).to be true
    end

    it 'returns true when simulation, stop_loss_enabled, and trailing_sl_enabled' do
      strategy = build(:strategy, :custom, user: user,
                       status: :simulation,
                       stop_loss_enabled: true, stop_loss_percentage: 2.0,
                       trailing_sl_enabled: true, trail_percentage: 1.0)
      expect(strategy.trailing_sl_active?).to be true
    end

    it 'returns false when draft' do
      strategy = build(:strategy, :custom, user: user,
                       status: :draft,
                       stop_loss_enabled: true, stop_loss_percentage: 2.0,
                       trailing_sl_enabled: true, trail_percentage: 1.0)
      expect(strategy.trailing_sl_active?).to be false
    end

    it 'returns false when inactive' do
      strategy = build(:strategy, :custom, user: user,
                       status: :inactive,
                       stop_loss_enabled: true, stop_loss_percentage: 2.0,
                       trailing_sl_enabled: true, trail_percentage: 1.0)
      expect(strategy.trailing_sl_active?).to be false
    end

    it 'returns false when stop_loss_enabled is false' do
      strategy = build(:strategy, :custom, user: user,
                       status: :live,
                       stop_loss_enabled: false,
                       trailing_sl_enabled: false, trail_percentage: nil)
      expect(strategy.trailing_sl_active?).to be false
    end

    it 'returns false when trailing_sl_enabled is false' do
      strategy = build(:strategy, :custom, user: user,
                       status: :live,
                       stop_loss_enabled: true, stop_loss_percentage: 2.0,
                       trailing_sl_enabled: false, trail_percentage: nil)
      expect(strategy.trailing_sl_active?).to be false
    end
  end

  describe '#is_custom?' do
    it 'returns true when pre_scan_type is custom' do
      strategy = build(:strategy, pre_scan_type: 'custom')
      expect(strategy.is_custom?).to be true
    end

    it 'returns false when pre_scan_type is not custom' do
      strategy = build(:strategy, pre_scan_type: 'screener_based')
      expect(strategy.is_custom?).to be false
    end
  end

  describe '#is_screener_based?' do
    it 'returns true when pre_scan_type is screener_based' do
      strategy = build(:strategy, pre_scan_type: 'screener_based')
      expect(strategy.is_screener_based?).to be true
    end

    it 'returns false when pre_scan_type is not screener_based' do
      strategy = build(:strategy, pre_scan_type: 'custom')
      expect(strategy.is_screener_based?).to be false
    end
  end

  describe '#instruments_to_scan' do
    let(:user) { create(:user) }
    let(:instrument1) { create(:instrument, :tradeable) }
    let(:instrument2) { create(:instrument, :tradeable) }

    context 'when custom' do
      it 'returns instruments from pre_rule_execution' do
        strategy = create(:strategy, :custom, user: user)
        RuleExecutions::Instrument.create(rule_execution: strategy.pre_rule_execution, instrument: instrument1)
        RuleExecutions::Instrument.create(rule_execution: strategy.pre_rule_execution, instrument: instrument2)

        expect(strategy.instruments_to_scan).to include(instrument1, instrument2)
      end
    end

    context 'when screener_based' do
      it 'returns instruments from screener' do
        screener = create(:screener, user: user)
        rule_execution = RuleExecution.create(
          source: screener,
          system_tag: 'screener_rule',
          executed_raw_rule: 'rule'
        )
        RuleExecutions::Instrument.create(rule_execution: rule_execution, instrument: instrument1)

        strategy = create(:strategy, :screener_based, screener: screener, run_screener_at: Time.current, user: user)

        expect(strategy.instruments_to_scan).to include(instrument1)
      end
    end

    context 'when neither custom nor screener_based' do
      it 'returns empty relation' do
        strategy = build(:strategy, pre_scan_type: nil, user: user)
        expect(strategy.instruments_to_scan).to be_empty
      end
    end
  end

  describe '#todays_execution' do
    let(:user) { create(:user) }
    let(:strategy) { create(:strategy, :custom, user: user) }

    around do |example|
      # Use noon local time to ensure date is same in both UTC and local timezone
      travel_to Date.current.noon do
        example.run
      end
    end

    it 'returns execution initiated today' do
      todays = Strategies::Execution.create(strategy: strategy, initiated_at: Time.current)
      Strategies::Execution.create(strategy: strategy, initiated_at: 1.day.ago)

      strategy.reload
      expect(strategy.todays_execution).to eq(todays)
    end

    it 'returns nil when no execution initiated today' do
      Strategies::Execution.create(strategy: strategy, initiated_at: 1.day.ago)

      strategy.reload
      expect(strategy.todays_execution).to be_nil
    end
  end

  describe '#position_type' do
    let(:user) { create(:user) }

    it 'defaults to long' do
      strategy = create(:strategy, :custom, user: user)
      expect(strategy).to be_long
    end

    it 'can be set to short' do
      strategy = create(:strategy, :custom, user: user, position_type: :short)
      expect(strategy).to be_short
    end
  end

  describe '#entry_transaction_type' do
    let(:user) { create(:user) }

    it 'returns buy for long position type' do
      strategy = build(:strategy, position_type: :long)
      expect(strategy.entry_transaction_type).to eq('buy')
    end

    it 'returns sell for short position type' do
      strategy = build(:strategy, position_type: :short)
      expect(strategy.entry_transaction_type).to eq('sell')
    end
  end

  describe '#exit_transaction_type' do
    it 'returns sell for long position type' do
      strategy = build(:strategy, position_type: :long)
      expect(strategy.exit_transaction_type).to eq('sell')
    end

    it 'returns buy for short position type' do
      strategy = build(:strategy, position_type: :short)
      expect(strategy.exit_transaction_type).to eq('buy')
    end
  end

  describe '#clear_redundant_pre_scan_data' do
    let(:user) { create(:user) }
    let(:screener) { create(:screener, user: user) }

    context 'when custom' do
      it 'clears screener_id and run_screener_at' do
        strategy = create(:strategy,
                         :custom,
                         screener: screener,
                         run_screener_at: Time.zone.now,
                         user: user)
        expect(strategy.screener_id).to be_nil
        expect(strategy.run_screener_at).to be_nil
      end
    end

    context 'when screener_based' do
      it 'clears pre_rule_execution' do
        strategy = create(:strategy,
                         :screener_based,
                         screener: screener,
                         run_screener_at: Time.zone.now,
                         user: user)
        expect(strategy.pre_rule_execution).to be_nil
      end
    end
  end

  describe '#clear_redundant_quantity_data' do
    let(:user) { create(:user) }

    context 'when fixed mode' do
      it 'clears max_margin_per_order' do
        strategy = create(:strategy, :custom, user: user,
                          quantity_mode: :fixed, quantity: 5, max_margin_per_order: 1000)
        expect(strategy.max_margin_per_order).to be_nil
      end

      it 'keeps quantity' do
        strategy = create(:strategy, :custom, user: user,
                          quantity_mode: :fixed, quantity: 5, max_margin_per_order: 1000)
        expect(strategy.quantity).to eq(5)
      end
    end

    context 'when margin_based mode' do
      it 'clears quantity' do
        strategy = create(:strategy, :custom, user: user,
                          quantity_mode: :margin_based, quantity: 5, max_margin_per_order: 1000)
        expect(strategy.quantity).to be_nil
      end

      it 'keeps max_margin_per_order' do
        strategy = create(:strategy, :custom, user: user,
                          quantity_mode: :margin_based, quantity: 5, max_margin_per_order: 1000)
        expect(strategy.max_margin_per_order).to eq(1000)
      end
    end

    context 'when margin_capped mode' do
      it 'keeps both quantity and max_margin_per_order' do
        strategy = create(:strategy, :custom, user: user,
                          quantity_mode: :margin_capped, quantity: 5, max_margin_per_order: 1000)
        expect(strategy.quantity).to eq(5)
        expect(strategy.max_margin_per_order).to eq(1000)
      end
    end
  end
end
