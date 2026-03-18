require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::SyncChargesJob, type: :job do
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

    context "when there are completed today orders without charges" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001",
               average_price: 100.0,
               filled_quantity: 10)
      end

      let(:charge_response) do
        {
          "status" => "success",
          "data" => [
            {
              "order_id" => order.broker_order_id,
              "charges" => {
                "brokerage" => 20.0,
                "transaction_tax" => 12.5,
                "transaction_tax_type" => "stt",
                "exchange_turnover_charge" => 3.25,
                "sebi_turnover_charge" => 0.01,
                "clearing_charge" => 0.0,
                "stamp_duty" => 1.5,
                "gst" => { "igst" => 0.0, "cgst" => 2.0, "sgst" => 2.0, "total" => 4.0 },
                "total" => 41.26
              }
            }
          ]
        }.with_indifferent_access
      end

      before do
        api_client = instance_double(Zerodha::ApiService, response: charge_response)
        allow(api_client).to receive(:orders_charges)
        allow(Zerodha::ApiService).to receive(:new).and_return(api_client)
      end

      it "creates a charge record for the order" do
        expect { described_class.new.perform }.to change(Orders::Charge, :count).by(1)
      end

      it "persists the charge attributes correctly" do
        described_class.new.perform

        charge = order.reload.charge
        expect(charge.brokerage).to eq(20.0)
        expect(charge.transaction_tax).to eq(12.5)
        expect(charge.transaction_tax_type).to eq("stt")
        expect(charge.total).to eq(41.26)
      end
    end

    context "when orders already have charges (idempotency)" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001")
      end
      let!(:existing_charge) { create(:order_charge, order: order) }

      it "does not call the API for orders that already have charges" do
        expect(Zerodha::ApiService).not_to receive(:new)

        described_class.new.perform
      end

      it "does not create duplicate charges" do
        expect { described_class.new.perform }.not_to change(Orders::Charge, :count)
      end
    end

    context "when orders are grouped by api_configuration_id" do
      let(:user) { create(:user) }
      let(:user_2) { create(:user) }
      let(:api_config_1) { create(:api_configuration, :authorized, user: user) }
      let(:api_config_2) { create(:api_configuration, :authorized, user: user_2) }
      let!(:order_1) do
        create(:order, :completed, user: user, api_configuration: api_config_1, broker_order_id: "111")
      end
      let!(:order_2) do
        create(:order, :completed, user: user_2, api_configuration: api_config_2, broker_order_id: "222")
      end

      let(:charge_data) do
        {
          "charges" => {
            "brokerage" => 20.0, "transaction_tax" => 12.5, "transaction_tax_type" => "stt",
            "exchange_turnover_charge" => 3.25, "sebi_turnover_charge" => 0.01,
            "clearing_charge" => 0.0, "stamp_duty" => 1.5,
            "gst" => { "igst" => 0.0, "cgst" => 2.0, "sgst" => 2.0, "total" => 4.0 },
            "total" => 41.26
          }
        }.with_indifferent_access
      end

      before do
        api_client = instance_double(Zerodha::ApiService, response: { "status" => "success", "data" => [ charge_data ] }.with_indifferent_access)
        allow(api_client).to receive(:orders_charges)
        allow(Zerodha::ApiService).to receive(:new).and_return(api_client)
      end

      it "makes one API call per api_configuration" do
        expect(Zerodha::ApiService).to receive(:new).twice

        described_class.new.perform
      end
    end

    context "when the API returns a failure" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               broker_order_id: "220101000001")
      end

      before do
        api_client = instance_double(Zerodha::ApiService, response: { "status" => "failed", "message" => "API error" }.with_indifferent_access)
        allow(api_client).to receive(:orders_charges)
        allow(Zerodha::ApiService).to receive(:new).and_return(api_client)
      end

      it "does not raise an error" do
        expect { described_class.new.perform }.not_to raise_error
      end

      it "does not create charge records" do
        expect { described_class.new.perform }.not_to change(Orders::Charge, :count)
      end
    end

    context "when there are no completed orders today" do
      it "completes without error" do
        expect { described_class.new.perform }.not_to raise_error
      end
    end

    context "when broker_order_id is nil" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, :authorized, user: user) }
      let!(:order) do
        create(:order, :completed, user: user, api_configuration: api_config, broker_order_id: nil)
      end

      it "skips orders without broker_order_id" do
        expect(Zerodha::ApiService).not_to receive(:new)

        described_class.new.perform
      end
    end
  end
end
