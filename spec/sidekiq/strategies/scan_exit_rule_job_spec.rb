require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Strategies::ScanExitRuleJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context 'with valid execution and entered instruments' do
      let(:user) { create(:user) }
      let(:strategy) { create(:strategy, :custom, user: user) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument) }

      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      before do
        entry_rule_execution = RuleExecution.create(
          source: execution,
          system_tag: 'entry_rule',
          executed_raw_rule: strategy.entry_rule
        )
        RuleExecutions::Instrument.create(
          rule_execution: entry_rule_execution,
          instrument: instrument
        )
      end

      it 'creates exit rule execution' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

        expect { described_class.new.perform(execution.id) }
          .to change { execution.exit_rule_executions.count }.by(1)
      end

      it 'calls TradingEngine::Rules::Evaluation with entered instruments, exit_rule, entry prices context, and exit rule_type' do
        service_double = instance_double(TradingEngine::Rules::Evaluation, call: [])
        expect(TradingEngine::Rules::Evaluation).to receive(:new).with(
          instrument_ids: execution.entered_instruments.distinct.ids,
          rules: strategy.exit_rule,
          context: { entry_prices: {} },
          rule_type: :exit
        ).and_return(service_double)

        described_class.new.perform(execution.id)
      end

      it 'preloads entry order average prices and passes them in context' do
        api_config = create(:api_configuration, user: user)
        strategy_with_config = create(:strategy, :custom, user: user, api_configuration: api_config)
        live_execution = Strategies::Execution.create(strategy: strategy_with_config, initiated_at: Time.current)

        entry_rule_exec = RuleExecution.create(
          source: live_execution,
          system_tag: 'entry_rule',
          executed_raw_rule: strategy_with_config.entry_rule
        )
        RuleExecutions::Instrument.create(rule_execution: entry_rule_exec, instrument: instrument)

        entry_order = create(:order,
          user: user,
          instrument: instrument,
          strategy: strategy_with_config,
          strategies_execution: live_execution,
          transaction_type: :buy,
          average_price: 105.50,
          filled_quantity: 1,
          status: :completed,
          parent_order_id: nil
        )

        service_double = instance_double(TradingEngine::Rules::Evaluation, call: [])
        expect(TradingEngine::Rules::Evaluation).to receive(:new).with(
          instrument_ids: [ instrument.id ],
          rules: strategy_with_config.exit_rule,
          context: { entry_prices: { instrument.id => entry_order.average_price } },
          rule_type: :exit
        ).and_return(service_double)

        described_class.new.perform(live_execution.id)
      end

      it 'includes cancelled entry orders with partial fills in entry_prices' do
        api_config = create(:api_configuration, user: user)
        strategy_with_config = create(:strategy, :custom, user: user, api_configuration: api_config)
        live_execution = Strategies::Execution.create(strategy: strategy_with_config, initiated_at: Time.current)

        entry_rule_exec = RuleExecution.create(
          source: live_execution,
          system_tag: 'entry_rule',
          executed_raw_rule: strategy_with_config.entry_rule
        )
        RuleExecutions::Instrument.create(rule_execution: entry_rule_exec, instrument: instrument)

        partial_order = create(:order,
          user: user,
          instrument: instrument,
          strategy: strategy_with_config,
          strategies_execution: live_execution,
          transaction_type: :buy,
          average_price: 102.0,
          status: :cancelled,
          filled_quantity: 3,
          parent_order_id: nil
        )

        service_double = instance_double(TradingEngine::Rules::Evaluation, call: [])
        expect(TradingEngine::Rules::Evaluation).to receive(:new).with(
          instrument_ids: [ instrument.id ],
          rules: strategy_with_config.exit_rule,
          context: { entry_prices: { instrument.id => partial_order.average_price } },
          rule_type: :exit
        ).and_return(service_double)

        described_class.new.perform(live_execution.id)
      end

      it 'stores executed_raw_rule from strategy exit_rule' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

        described_class.new.perform(execution.id)

        exit_rule_exec = execution.exit_rule_executions.last
        expect(exit_rule_exec.executed_raw_rule).to eq(strategy.exit_rule)
      end

      it 'creates rule_execution_instruments for matching instruments' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

        expect { described_class.new.perform(execution.id) }
          .to change(RuleExecutions::Instrument, :count).by(1)
      end

      it 'does not create rule_execution_instruments when no matches' do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

        pre_count = RuleExecutions::Instrument.count
        described_class.new.perform(execution.id)

        # Only the exit_rule_execution is created, no instruments linked
        expect(RuleExecutions::Instrument.count).to eq(pre_count)
      end

      context 'notification dispatch' do
        before do
          allow(Rails.application.credentials).to receive(:host_url).and_return('https://example.com')
        end

        it 'creates a RuleExecutionNotification when instruments match' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          expect { described_class.new.perform(execution.id) }
            .to change(RuleExecutionNotification, :count).by(1)
        end

        it 'sets the correct recipient on the notification' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          notification = RuleExecutionNotification.last
          expect(notification.recipient).to eq(user)
        end

        it 'sets the correct message with strategy name and URL' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          notification = RuleExecutionNotification.last
          expect(notification.message).to include("Exit Rule executed for Strategy: #{strategy.name}")
          expect(notification.message).to include("https://example.com/strategies/#{strategy.id}")
        end

        it 'associates notification with the exit rule execution' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          described_class.new.perform(execution.id)

          exit_rule_exec = execution.exit_rule_executions.last
          expect(exit_rule_exec.rule_execution_notifications.count).to eq(1)
        end

        it 'does not create notification when no instruments match' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])

          expect { described_class.new.perform(execution.id) }
            .not_to change(RuleExecutionNotification, :count)
        end
      end
    end

    context 'with no entered instruments' do
      let(:user) { create(:user) }
      let(:strategy) { create(:strategy, :custom, user: user) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      it 'returns early without calling TradingEngine::Rules::Evaluation' do
        expect(TradingEngine::Rules::Evaluation).not_to receive(:new)

        described_class.new.perform(execution.id)
      end

      it 'does not create exit rule execution' do
        expect { described_class.new.perform(execution.id) }
          .not_to change { execution.exit_rule_executions.count }
      end
    end

    context 'with invalid execution_id' do
      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      it 'raises ActiveRecord::RecordNotFound' do
        expect { described_class.new.perform(999999) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'auto order execution' do
      let(:user) { create(:user) }
      let(:instrument) { create(:instrument) }

      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      before do
        allow(Rails.application.credentials).to receive(:host_url).and_return('https://example.com')
      end

      context 'when strategy is live' do
        let(:api_config) { create(:api_configuration, user: user) }
        let(:strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
        let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
        let(:instrument) { create(:instrument, :tradeable) }

        before do
          entry_rule_execution = RuleExecution.create(
            source: execution,
            system_tag: 'entry_rule',
            executed_raw_rule: strategy.entry_rule
          )
          RuleExecutions::Instrument.create(
            rule_execution: entry_rule_execution,
            instrument: instrument
          )
          create(:order, :completed, user: user, instrument: instrument,
                 api_configuration: api_config, strategy: strategy, strategies_execution: execution)
        end

        it 'enqueues ExitExecutionJob' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          Sidekiq::Testing.fake! do
            Orders::ExitExecutionJob.jobs.clear
            described_class.new.perform(execution.id)
            expect(Orders::ExitExecutionJob.jobs.size).to eq(1)
          end
        end
      end

      context 'when strategy is simulation' do
        let(:api_config) { create(:api_configuration, user: user) }
        let(:strategy) { create(:strategy, :custom, :simulation, user: user, api_configuration: api_config) }
        let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
        let(:instrument) { create(:instrument, :tradeable) }

        before do
          entry_rule_execution = RuleExecution.create(
            source: execution,
            system_tag: 'entry_rule',
            executed_raw_rule: strategy.entry_rule
          )
          RuleExecutions::Instrument.create(
            rule_execution: entry_rule_execution,
            instrument: instrument
          )
          create(:order, :completed, user: user, instrument: instrument,
                 api_configuration: api_config, strategy: strategy, strategies_execution: execution)
        end

        it 'enqueues ExitExecutionJob for simulation mode' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          Sidekiq::Testing.fake! do
            Orders::ExitExecutionJob.jobs.clear
            described_class.new.perform(execution.id)
            expect(Orders::ExitExecutionJob.jobs.size).to eq(1)
          end
        end
      end

      context 'when strategy is draft' do
        let(:strategy) { create(:strategy, :custom, user: user) }
        let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }

        before do
          entry_rule_execution = RuleExecution.create(
            source: execution,
            system_tag: 'entry_rule',
            executed_raw_rule: strategy.entry_rule
          )
          RuleExecutions::Instrument.create(
            rule_execution: entry_rule_execution,
            instrument: instrument
          )
        end

        it 'does not enqueue ExitExecutionJob' do
          allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([ instrument.id ])

          Sidekiq::Testing.fake! do
            Orders::ExitExecutionJob.jobs.clear
            described_class.new.perform(execution.id)
            expect(Orders::ExitExecutionJob.jobs.size).to eq(0)
          end
        end
      end
    end

    context 'order-based exit scanning for active strategies' do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }
      let(:strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
      let(:execution) { Strategies::Execution.create(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }

      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) do
          example.run
        end
      end

      before do
        allow(Rails.application.credentials).to receive(:host_url).and_return('https://example.com')
        entry_rule_execution = RuleExecution.create(
          source: execution, system_tag: 'entry_rule', executed_raw_rule: strategy.entry_rule
        )
        RuleExecutions::Instrument.create(rule_execution: entry_rule_execution, instrument: instrument)
      end

      it 'scans instrument with entry order and no exit order' do
        entry_order = create(:order, :completed, user: user, instrument: instrument,
               api_configuration: api_config, strategy: strategy, strategies_execution: execution)

        service_double = instance_double(TradingEngine::Rules::Evaluation, call: [])
        expect(TradingEngine::Rules::Evaluation).to receive(:new).with(
          instrument_ids: execution.instruments_pending_exit.distinct.ids,
          rules: strategy.exit_rule,
          context: { entry_prices: { instrument.id => entry_order.average_price } },
          rule_type: :exit
        ).and_return(service_double)

        described_class.new.perform(execution.id)
      end

      it 'returns early when entry order is rejected' do
        create(:order, :rejected, user: user, instrument: instrument,
               api_configuration: api_config, strategy: strategy, strategies_execution: execution)

        expect(TradingEngine::Rules::Evaluation).not_to receive(:new)
        described_class.new.perform(execution.id)
      end

      it 'returns early when exit order already active' do
        entry_order = create(:order, :completed, user: user, instrument: instrument,
                             api_configuration: api_config, strategy: strategy, strategies_execution: execution)
        create(:order, :placed, :sell, user: user, instrument: instrument,
               api_configuration: api_config, strategy: strategy, strategies_execution: execution,
               parent_order_id: entry_order.id)

        expect(TradingEngine::Rules::Evaluation).not_to receive(:new)
        described_class.new.perform(execution.id)
      end

      it 'scans instrument when exit order was rejected (retry)' do
        entry_order = create(:order, :completed, user: user, instrument: instrument,
                             api_configuration: api_config, strategy: strategy, strategies_execution: execution)
        create(:order, :rejected, :sell, user: user, instrument: instrument,
               api_configuration: api_config, strategy: strategy, strategies_execution: execution,
               parent_order_id: entry_order.id)

        service_double = instance_double(TradingEngine::Rules::Evaluation, call: [])
        expect(TradingEngine::Rules::Evaluation).to receive(:new).and_return(service_double)

        described_class.new.perform(execution.id)
      end

      it 'returns early when no orders exist' do
        expect(TradingEngine::Rules::Evaluation).not_to receive(:new)
        described_class.new.perform(execution.id)
      end
    end

    context 'pending SL order recovery' do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:entry_order) do
        create(:order, :completed,
               user: user, api_configuration: api_config,
               strategy: strategy, strategies_execution: execution,
               instrument: instrument, transaction_type: "buy",
               filled_quantity: 5, average_price: 200.0)
      end

      around do |example|
        travel_to(Time.zone.local(2024, 1, 15, 10, 0, 0)) { example.run }
      end

      before do
        allow(TradingEngine::Rules::Evaluation).to receive_message_chain(:new, :call).and_return([])
      end

      context 'when a pending SL order exists' do
        let!(:pending_sl_order) do
          create(:order,
                 user: user, api_configuration: api_config,
                 strategy: strategy, strategies_execution: execution,
                 instrument: instrument, transaction_type: "sell",
                 order_type: "sl_m", trigger_price: 196.0,
                 stop_loss: true, parent_order: entry_order,
                 status: "pending")
        end

        it 'calls PlaceService for the pending SL order' do
          expect(Orders::PlaceService).to receive(:call).with(order: pending_sl_order)

          described_class.new.perform(execution.id)
        end

        it 'does not raise when PlaceService raises PlacementError' do
          allow(Orders::PlaceService).to receive(:call)
            .and_raise(Orders::PlaceService::PlacementError, "broker rejected")

          expect { described_class.new.perform(execution.id) }.not_to raise_error
        end

        it 'captures PlacementError to Sentry and continues' do
          allow(Orders::PlaceService).to receive(:call)
            .and_raise(Orders::PlaceService::PlacementError, "broker rejected")

          expect(Sentry).to receive(:capture_exception)

          described_class.new.perform(execution.id)
        end
      end

      context 'when no pending SL orders exist' do
        it 'does not call PlaceService' do
          expect(Orders::PlaceService).not_to receive(:call)

          described_class.new.perform(execution.id)
        end
      end

      context 'when strategy is simulation' do
        let(:strategy) do
          create(:strategy, :custom, :simulation,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let!(:pending_sim_sl_order) do
          create(:order,
                 user: user, api_configuration: api_config,
                 strategy: strategy, strategies_execution: execution,
                 instrument: instrument, transaction_type: "sell",
                 order_type: "sl_m", trigger_price: 196.0,
                 stop_loss: true, parent_order: entry_order,
                 status: "pending")
        end

        it 'skips SL recovery entirely (simulation SLs start as trigger_pending, not pending)' do
          expect(Orders::PlaceService).not_to receive(:call)
          described_class.new.perform(execution.id)
          expect(pending_sim_sl_order.reload.status).to eq("pending")
        end
      end
    end
  end
end
