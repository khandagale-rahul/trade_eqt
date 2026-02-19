require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::ProcessPostbackJob, type: :job do
  describe "#perform" do
    it "includes Sidekiq::Job" do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async(1, {}) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "with valid order postback" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               api_key: "test_key",
               api_secret: "test_secret")
      end
      let(:order) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001")
      end
      let(:postback_params) do
        {
          "order_id" => "220101000001",
          "status" => "COMPLETE",
          "filled_quantity" => "10",
          "pending_quantity" => "0",
          "average_price" => "100.50"
        }
      end

      before { order }

      it "calls PostbackHandler with the correct params" do
        expect(Orders::PostbackHandler).to receive(:call).with(
          api_config: api_config,
          params: hash_including("order_id" => "220101000001"),
          logger: anything
        )

        described_class.new.perform(api_config.id, postback_params)
      end

      it "updates the order status" do
        described_class.new.perform(api_config.id, postback_params)

        order.reload
        expect(order.status).to eq("completed")
        expect(order.filled_quantity).to eq(10)
      end
    end

    context "when order is not found" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               api_key: "test_key",
               api_secret: "test_secret")
      end
      let(:postback_params) do
        {
          "order_id" => "nonexistent_order",
          "status" => "COMPLETE"
        }
      end

      it "does not raise an error" do
        expect {
          described_class.new.perform(api_config.id, postback_params)
        }.not_to raise_error
      end
    end

    context "when api_config is not found" do
      it "raises ActiveRecord::RecordNotFound" do
        expect {
          described_class.new.perform(999999, {})
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end
end
