require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::SyncFromBrokerJob, type: :job do
  describe "#perform" do
    it "includes Sidekiq::Job" do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "when there are active orders with broker_order_id" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:active_order) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001")
      end

      before do
        allow(Orders::SyncFromBrokerService).to receive(:call).and_return({ status: "success" })
      end

      it "calls SyncFromBrokerService for each active order" do
        expect(Orders::SyncFromBrokerService).to receive(:call).with(order: active_order)

        described_class.new.perform
      end
    end

    context "when there are active orders without broker_order_id" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:pending_order) do
        create(:order,
               user: user,
               api_configuration: api_config,
               broker_order_id: nil,
               status: "pending")
      end

      it "does not call SyncFromBrokerService for orders without broker_order_id" do
        expect(Orders::SyncFromBrokerService).not_to receive(:call)

        described_class.new.perform
      end
    end

    context "when there are no active orders" do
      it "completes without error" do
        expect { described_class.new.perform }.not_to raise_error
      end
    end

    context "when SyncFromBrokerService raises an error for one order" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:order_1) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001")
      end
      let!(:order_2) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000002")
      end

      before do
        call_count = 0
        allow(Orders::SyncFromBrokerService).to receive(:call) do
          call_count += 1
          if call_count == 1
            raise StandardError, "unexpected error"
          else
            { status: "success" }
          end
        end
      end

      it "continues processing remaining orders" do
        expect(Orders::SyncFromBrokerService).to receive(:call).twice

        described_class.new.perform
      end

      it "does not raise an error" do
        expect { described_class.new.perform }.not_to raise_error
      end
    end

    context "when SyncFromBrokerService returns mixed results" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:order_synced) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001")
      end
      let!(:order_skipped) do
        create(:order, :open,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000002")
      end
      let!(:order_failed) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000003")
      end

      before do
        order_ids = [ order_synced.id, order_skipped.id, order_failed.id ]
        results = {
          order_synced.id => { status: "success" },
          order_skipped.id => { status: "skipped" },
          order_failed.id => { status: "failed", message: "API error" }
        }

        allow(Orders::SyncFromBrokerService).to receive(:call) do |args|
          results[args[:order].id]
        end
      end

      it "processes all orders without error" do
        expect { described_class.new.perform }.not_to raise_error
      end
    end
  end
end
