require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::SyncTradesJob, type: :job do
  describe "#perform" do
    it "includes Sidekiq::Job" do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "with valid order" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let(:order) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220303000123456",
               filled_quantity: 10)
      end

      let(:trades_response) do
        {
          success: true,
          trades: [
            {
              reference_number: "50000000001",
              exchange_reference_number: "321654987",
              quantity: 10,
              price: 150.50,
              transaction_type: "BUY",
              traded_at: "2024-03-03 10:15:03",
              broker_data: {}
            }
          ],
          raw_response: {}
        }
      end

      before do
        adapter = instance_double(Orders::Adapters::ZerodhaAdapter)
        allow(Orders::Adapters::ZerodhaAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:fetch_trades).and_return(trades_response)
      end

      it "calls SyncTradesService with the order" do
        expect(Orders::SyncTradesService).to receive(:call).with(order: order).and_call_original

        described_class.new.perform(order.id)
      end

      it "creates trade records" do
        expect { described_class.new.perform(order.id) }
          .to change(Trade, :count).by(1)
      end
    end

    context "when order is not found" do
      it "does not raise an error" do
        expect {
          described_class.new.perform(999999)
        }.not_to raise_error
      end
    end

    context "when order has no fills" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let(:order) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220303000123456",
               filled_quantity: 0)
      end

      it "skips without calling the adapter" do
        expect(Orders::Adapters::ZerodhaAdapter).not_to receive(:new)

        described_class.new.perform(order.id)
      end
    end
  end
end
