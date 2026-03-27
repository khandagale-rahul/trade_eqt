require "rails_helper"

RSpec.describe Order, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:instrument) }
    it { is_expected.to belong_to(:api_configuration) }
    it { is_expected.to belong_to(:strategy).optional }
    it { is_expected.to belong_to(:strategies_execution).optional }
    it { is_expected.to belong_to(:rule_executions_instrument).optional }
    it { is_expected.to belong_to(:parent_order).optional }
    it { is_expected.to have_many(:child_orders) }
    it { is_expected.to have_many(:status_histories) }
    it { is_expected.to have_many(:trades) }
  end

  describe "validations" do
    subject { build(:order) }

    it { is_expected.to validate_presence_of(:transaction_type) }
    it { is_expected.to validate_presence_of(:order_type) }
    it { is_expected.to validate_presence_of(:product_type) }
    it { is_expected.to validate_presence_of(:quantity) }
    it { is_expected.to validate_presence_of(:exchange) }
    it { is_expected.to validate_numericality_of(:quantity).is_greater_than(0).only_integer }
    it { is_expected.to validate_length_of(:tag).is_at_most(20) }

    context "when order_type is LIMIT" do
      subject { build(:order, :limit) }

      it { is_expected.to validate_presence_of(:price) }
    end

    context "when order_type is SL-M" do
      subject { build(:order, order_type: :sl_m, trigger_price: nil) }

      it { is_expected.to validate_presence_of(:trigger_price) }
    end
  end

  describe "scopes" do
    describe ".active" do
      it "returns orders with pending, placed, open, or trigger_pending status" do
        pending_order = create(:order, status: "pending")
        placed_order = create(:order, :placed)
        open_order = create(:order, :open)
        completed_order = create(:order, :completed)
        rejected_order = create(:order, :rejected)

        expect(Order.active).to include(pending_order, placed_order, open_order)
        expect(Order.active).not_to include(completed_order, rejected_order)
      end
    end

    describe ".completed" do
      it "returns only completed orders" do
        completed_order = create(:order, :completed)
        pending_order = create(:order)

        expect(Order.completed).to eq([ completed_order ])
      end
    end

    describe ".today" do
      it "returns only orders created today" do
        today_order = create(:order)
        yesterday_order = create(:order, created_at: 1.day.ago)

        expect(Order.today).to eq([ today_order ])
      end
    end
  end

  describe "instance methods" do
    describe "#fully_filled?" do
      it "returns true when filled_quantity equals quantity" do
        order = build(:order, quantity: 10, filled_quantity: 10)
        expect(order).to be_fully_filled
      end

      it "returns false when filled_quantity is less than quantity" do
        order = build(:order, quantity: 10, filled_quantity: 5)
        expect(order).not_to be_fully_filled
      end
    end

    describe "#partially_filled?" do
      it "returns true when filled_quantity is positive but less than quantity" do
        order = build(:order, quantity: 10, filled_quantity: 5)
        expect(order).to be_partially_filled
      end

      it "returns false when filled_quantity is zero" do
        order = build(:order, quantity: 10, filled_quantity: 0)
        expect(order).not_to be_partially_filled
      end

      it "returns false when fully filled" do
        order = build(:order, quantity: 10, filled_quantity: 10)
        expect(order).not_to be_partially_filled
      end
    end

    describe "#broker_name" do
      it "returns the api_configuration api_name" do
        api_config = build(:api_configuration, api_name: :zerodha)
        order = build(:order, api_configuration: api_config)
        expect(order.broker_name).to eq("zerodha")
      end
    end

    describe "#paired_order" do
      it "returns parent_order for an exit order" do
        entry_order = create(:order)
        exit_order = create(:order, :sell, parent_order: entry_order, user: entry_order.user, api_configuration: entry_order.api_configuration)

        expect(exit_order.paired_order).to eq(entry_order)
      end

      it "returns the first child_order for an entry order" do
        entry_order = create(:order)
        exit_order = create(:order, :sell, parent_order: entry_order, user: entry_order.user, api_configuration: entry_order.api_configuration)

        expect(entry_order.paired_order).to eq(exit_order)
      end

      it "returns nil when no pair exists" do
        order = create(:order)

        expect(order.paired_order).to be_nil
      end
    end

    describe "#entry_order?" do
      it "returns true when parent_order_id is nil" do
        order = build(:order, parent_order: nil)
        expect(order).to be_entry_order
      end

      it "returns false when parent_order_id is present" do
        entry_order = create(:order)
        exit_order = build(:order, :sell, parent_order: entry_order)
        expect(exit_order).not_to be_entry_order
      end
    end

    describe "#exit_order?" do
      it "returns true when parent_order_id is present" do
        entry_order = create(:order)
        exit_order = build(:order, :sell, parent_order: entry_order)
        expect(exit_order).to be_exit_order
      end

      it "returns false when parent_order_id is nil" do
        order = build(:order, parent_order: nil)
        expect(order).not_to be_exit_order
      end
    end

    describe "#realized_pnl" do
      it "calculates profit for a long trade (buy entry, sell exit)" do
        entry_order = create(:order, :completed, quantity: 10, filled_quantity: 10, average_price: 100.0)
        exit_order = create(:order, :completed, :sell,
                            parent_order: entry_order,
                            user: entry_order.user,
                            api_configuration: entry_order.api_configuration,
                            quantity: 10, filled_quantity: 10, average_price: 110.0)

        expect(exit_order.realized_pnl).to eq(100.0)
        expect(entry_order.realized_pnl).to eq(100.0)
      end

      it "calculates loss for a long trade" do
        entry_order = create(:order, :completed, quantity: 5, filled_quantity: 5, average_price: 200.0)
        exit_order = create(:order, :completed, :sell,
                            parent_order: entry_order,
                            user: entry_order.user,
                            api_configuration: entry_order.api_configuration,
                            quantity: 5, filled_quantity: 5, average_price: 190.0)

        expect(exit_order.realized_pnl).to eq(-50.0)
      end

      it "uses the minimum of filled quantities for partial fills" do
        entry_order = create(:order, :completed, quantity: 10, filled_quantity: 10, average_price: 100.0)
        exit_order = create(:order, :completed, :sell,
                            parent_order: entry_order,
                            user: entry_order.user,
                            api_configuration: entry_order.api_configuration,
                            quantity: 10, filled_quantity: 7, average_price: 120.0)

        expect(exit_order.realized_pnl).to eq(140.0) # (120 - 100) * 7
      end

      it "returns nil when no paired order exists" do
        order = create(:order, :completed, filled_quantity: 10, average_price: 100.0)

        expect(order.realized_pnl).to be_nil
      end

      it "returns nil when average_price is missing on buy side" do
        entry_order = create(:order, quantity: 10, filled_quantity: 0, average_price: nil)
        exit_order = create(:order, :sell,
                            parent_order: entry_order,
                            user: entry_order.user,
                            api_configuration: entry_order.api_configuration,
                            quantity: 10, filled_quantity: 10, average_price: 110.0)

        expect(exit_order.realized_pnl).to be_nil
      end

      it "returns nil when average_price is zero" do
        entry_order = create(:order, :completed, quantity: 10, filled_quantity: 10, average_price: 0.0)
        exit_order = create(:order, :completed, :sell,
                            parent_order: entry_order,
                            user: entry_order.user,
                            api_configuration: entry_order.api_configuration,
                            quantity: 10, filled_quantity: 10, average_price: 110.0)

        expect(exit_order.realized_pnl).to be_nil
      end
    end
  end

  describe "callbacks" do
    describe "after status change" do
      it "creates a status history record" do
        order = create(:order)
        expect {
          order.update!(status: "placed", broker_order_id: "12345", placed_at: Time.current, status_changed_at: Time.current)
        }.to change { order.status_histories.count }.by(1)

        history = order.status_histories.last
        expect(history.from_status).to eq("pending")
        expect(history.to_status).to eq("placed")
      end
    end

    describe "SL adjustment job scheduling" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:execution) { create(:strategies_execution, strategy: strategy) }
      let(:instrument) { create(:instrument, :tradeable) }

      it "enqueues AdjustExitQuantityJob when entry order completes with fills" do
        order = create(:order, :placed,
                       user: user,
                       api_configuration: api_config,
                       strategy: strategy,
                       strategies_execution: execution,
                       instrument: instrument,
                       transaction_type: "buy")

        expect(Orders::AdjustExitQuantityJob).to receive(:perform_async).with(order.id)

        order.update!(status: "completed", filled_quantity: 5, average_price: 200.0, status_changed_at: Time.current)
      end

      it "does not enqueue when status changes but filled_quantity is zero" do
        order = create(:order,
                       user: user,
                       api_configuration: api_config,
                       strategy: strategy,
                       strategies_execution: execution,
                       instrument: instrument,
                       transaction_type: "buy")

        expect(Orders::AdjustExitQuantityJob).not_to receive(:perform_async)

        order.update!(status: "placed", broker_order_id: "12345", placed_at: Time.current, status_changed_at: Time.current)
      end

      it "enqueues AdjustExitQuantityJob when filled_quantity increases (status unchanged)" do
        order = create(:order, :open,
                       user: user,
                       api_configuration: api_config,
                       strategy: strategy,
                       strategies_execution: execution,
                       instrument: instrument,
                       transaction_type: "buy",
                       filled_quantity: 0)

        expect(Orders::AdjustExitQuantityJob).to receive(:perform_async).with(order.id)

        order.update!(filled_quantity: 5, average_price: 200.0)
      end

      it "does not enqueue job for exit orders (has a parent)" do
        entry_order = create(:order, :completed,
                             user: user,
                             api_configuration: api_config,
                             strategy: strategy,
                             strategies_execution: execution,
                             instrument: instrument,
                             transaction_type: "buy")
        exit_order = create(:order, :placed, :sell,
                            user: user,
                            api_configuration: api_config,
                            strategy: strategy,
                            strategies_execution: execution,
                            instrument: instrument,
                            parent_order: entry_order)

        expect(Orders::AdjustExitQuantityJob).not_to receive(:perform_async)

        exit_order.update!(status: "completed", filled_quantity: 1, average_price: 195.0, status_changed_at: Time.current)
      end

      it "enqueues job for simulation strategy with SL enabled" do
        sim_strategy = create(:strategy, :custom, :simulation,
                              user: user,
                              api_configuration: api_config,
                              stop_loss_enabled: true,
                              stop_loss_percentage: 2.0)
        sim_execution = create(:strategies_execution, strategy: sim_strategy)
        order = create(:order, :placed,
                       user: user,
                       api_configuration: api_config,
                       strategy: sim_strategy,
                       strategies_execution: sim_execution,
                       instrument: instrument,
                       transaction_type: "buy")

        expect(Orders::AdjustExitQuantityJob).to receive(:perform_async).with(order.id)

        order.update!(status: "completed", filled_quantity: 5, average_price: 200.0, status_changed_at: Time.current)
      end

      it "does not enqueue job when strategy is inactive" do
        inactive_strategy = create(:strategy, :custom, :live,
                                   user: user,
                                   api_configuration: api_config,
                                   stop_loss_enabled: true,
                                   stop_loss_percentage: 2.0).tap { |s| s.update_columns(status: :inactive) }
        inactive_execution = create(:strategies_execution, strategy: inactive_strategy)
        order = create(:order, :placed,
                       user: user,
                       api_configuration: api_config,
                       strategy: inactive_strategy,
                       strategies_execution: inactive_execution,
                       instrument: instrument,
                       transaction_type: "buy")

        expect(Orders::AdjustExitQuantityJob).not_to receive(:perform_async)

        order.update!(status: "completed", filled_quantity: 5, average_price: 200.0, status_changed_at: Time.current)
      end

      it "does not enqueue job when stop_loss_enabled is false" do
        no_sl_strategy = create(:strategy, :custom, :live,
                                user: user,
                                api_configuration: api_config,
                                stop_loss_enabled: false)
        no_sl_execution = create(:strategies_execution, strategy: no_sl_strategy)
        order = create(:order, :placed,
                       user: user,
                       api_configuration: api_config,
                       strategy: no_sl_strategy,
                       strategies_execution: no_sl_execution,
                       instrument: instrument,
                       transaction_type: "buy")

        expect(Orders::AdjustExitQuantityJob).not_to receive(:perform_async)

        order.update!(status: "completed", filled_quantity: 5, average_price: 200.0, status_changed_at: Time.current)
      end
    end

    describe "cancel parent entry on exit completion" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }
      let(:instrument) { create(:instrument, :tradeable) }

      context "when exit order completes on a live strategy with active parent" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 50,
                 average_price: 200.0)
        end
        let(:exit_order) do
          create(:order, :placed, :sell,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 parent_order: entry_order,
                 quantity: 50,
                 filled_quantity: 0)
        end

        it "enqueues CancelParentEntryJob" do
          expect(Orders::CancelParentEntryJob).to receive(:perform_async).with(exit_order.id)

          exit_order.update!(status: "completed", filled_quantity: 50, average_price: 195.0, status_changed_at: Time.current)
        end
      end

      context "when exit order completes on a simulation strategy with active parent" do
        let(:strategy) do
          create(:strategy, :custom, :simulation,
                 user: user,
                 api_configuration: api_config)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 50,
                 average_price: 200.0)
        end
        let(:exit_order) do
          create(:order, :placed, :sell,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 parent_order: entry_order,
                 quantity: 50,
                 filled_quantity: 0)
        end

        it "enqueues CancelParentEntryJob (simulation follows same path as live)" do
          expect(Orders::CancelParentEntryJob).to receive(:perform_async).with(exit_order.id)

          exit_order.update!(status: "completed", filled_quantity: 50, average_price: 195.0, status_changed_at: Time.current)
        end
      end

      context "when exit order completes on a simulation strategy but parent is already completed" do
        let(:strategy) do
          create(:strategy, :custom, :simulation,
                 user: user,
                 api_configuration: api_config)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :completed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 100,
                 average_price: 200.0)
        end
        let(:exit_order) do
          create(:order, :placed, :sell,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 parent_order: entry_order,
                 quantity: 100,
                 filled_quantity: 0)
        end

        it "does not enqueue CancelParentEntryJob (parent already in terminal state)" do
          expect(Orders::CancelParentEntryJob).not_to receive(:perform_async)

          exit_order.update!(status: "completed", filled_quantity: 100, average_price: 195.0, status_changed_at: Time.current)
        end
      end

      context "when exit order completes but parent is already completed" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :completed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 100,
                 average_price: 200.0)
        end
        let(:exit_order) do
          create(:order, :placed, :sell,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 parent_order: entry_order,
                 quantity: 100,
                 filled_quantity: 0)
        end

        it "does not enqueue CancelParentEntryJob" do
          expect(Orders::CancelParentEntryJob).not_to receive(:perform_async)

          exit_order.update!(status: "completed", filled_quantity: 100, average_price: 195.0, status_changed_at: Time.current)
        end
      end

      context "when entry order completes (not an exit order)" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: false)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :placed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 10,
                 filled_quantity: 0)
        end

        it "does not enqueue CancelParentEntryJob" do
          expect(Orders::CancelParentEntryJob).not_to receive(:perform_async)

          entry_order.update!(status: "completed", filled_quantity: 10, average_price: 200.0, status_changed_at: Time.current)
        end
      end
    end

    describe "residual exit job scheduling on SL completion" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:execution) { create(:strategies_execution, strategy: strategy) }
      let(:entry_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 10,
               average_price: 200.0)
      end
      let(:sl_order) do
        create(:order, :placed, :sell,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               stop_loss: true,
               quantity: 7,
               filled_quantity: 0,
               parent_order: entry_order)
      end

      it "enqueues PlaceResidualExitJob when a live SL exit completes" do
        expect(Orders::PlaceResidualExitJob).to receive(:perform_async).with(sl_order.id)

        sl_order.update!(status: "completed", filled_quantity: 7, average_price: 196.0, status_changed_at: Time.current)
      end

      it "does not enqueue when the exit is not an SL order" do
        non_sl_exit = create(:order, :placed, :sell,
                             user: user,
                             api_configuration: api_config,
                             strategy: strategy,
                             strategies_execution: execution,
                             instrument: instrument,
                             stop_loss: false,
                             quantity: 7,
                             filled_quantity: 0,
                             parent_order: entry_order)

        expect(Orders::PlaceResidualExitJob).not_to receive(:perform_async)

        non_sl_exit.update!(status: "completed", filled_quantity: 7, average_price: 196.0, status_changed_at: Time.current)
      end

      it "does not enqueue when strategy is simulation" do
        sim_strategy = create(:strategy, :custom, :simulation,
                              user: user,
                              api_configuration: api_config,
                              stop_loss_enabled: true,
                              stop_loss_percentage: 2.0)
        sim_execution = create(:strategies_execution, strategy: sim_strategy)
        sim_entry = create(:order, :completed,
                           user: user,
                           api_configuration: api_config,
                           strategy: sim_strategy,
                           strategies_execution: sim_execution,
                           instrument: instrument,
                           transaction_type: "buy",
                           quantity: 10,
                           filled_quantity: 10,
                           average_price: 200.0)
        sim_sl = create(:order, :placed, :sell,
                        user: user,
                        api_configuration: api_config,
                        strategy: sim_strategy,
                        strategies_execution: sim_execution,
                        instrument: instrument,
                        stop_loss: true,
                        quantity: 7,
                        filled_quantity: 0,
                        parent_order: sim_entry)

        expect(Orders::PlaceResidualExitJob).not_to receive(:perform_async)

        sim_sl.update!(status: "completed", filled_quantity: 7, average_price: 196.0, status_changed_at: Time.current)
      end
    end

    describe "cancel orphaned SL on entry cancellation" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }
      let(:instrument) { create(:instrument, :tradeable) }

      context "when a live entry order with partial fill and SL enabled is cancelled" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 50)
        end

        it "enqueues CancelOrphanedSlJob" do
          expect(Orders::CancelOrphanedSlJob).to receive(:perform_async).with(entry_order.id)

          entry_order.update!(status: "cancelled", status_changed_at: Time.current)
        end
      end

      context "when entry order is cancelled with no fills" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 0)
        end

        it "does not enqueue CancelOrphanedSlJob" do
          expect(Orders::CancelOrphanedSlJob).not_to receive(:perform_async)

          entry_order.update!(status: "cancelled", status_changed_at: Time.current)
        end
      end

      context "when entry is cancelled on a simulation strategy with SL enabled" do
        let(:strategy) do
          create(:strategy, :custom, :simulation,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 50)
        end

        it "enqueues CancelOrphanedSlJob (simulation has stop_loss_active?)" do
          expect(Orders::CancelOrphanedSlJob).to receive(:perform_async).with(entry_order.id)

          entry_order.update!(status: "cancelled", status_changed_at: Time.current)
        end
      end

      context "when entry is cancelled but stop_loss is disabled" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: false)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 50)
        end

        it "does not enqueue CancelOrphanedSlJob" do
          expect(Orders::CancelOrphanedSlJob).not_to receive(:perform_async)

          entry_order.update!(status: "cancelled", status_changed_at: Time.current)
        end
      end

      context "when an exit order (not entry) is cancelled" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:execution) { create(:strategies_execution, strategy: strategy) }
        let(:entry_order) do
          create(:order, :completed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 100,
                 filled_quantity: 100)
        end
        let(:exit_order) do
          create(:order, :open, :sell,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 parent_order: entry_order,
                 quantity: 100)
        end

        it "does not enqueue CancelOrphanedSlJob" do
          expect(Orders::CancelOrphanedSlJob).not_to receive(:perform_async)

          exit_order.update!(status: "cancelled", status_changed_at: Time.current)
        end
      end
    end
  end
end
