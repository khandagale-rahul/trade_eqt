require "rails_helper"

RSpec.describe Orders::StatusMapper do
  describe ".call" do
    context "for zerodha broker" do
      it "maps OPEN to open" do
        expect(described_class.call(broker: "zerodha", status: "OPEN")).to eq("open")
      end

      it "maps COMPLETE to completed" do
        expect(described_class.call(broker: "zerodha", status: "COMPLETE")).to eq("completed")
      end

      it "maps CANCELLED to cancelled" do
        expect(described_class.call(broker: "zerodha", status: "CANCELLED")).to eq("cancelled")
      end

      it "maps REJECTED to rejected" do
        expect(described_class.call(broker: "zerodha", status: "REJECTED")).to eq("rejected")
      end

      it "maps TRIGGER PENDING to trigger_pending" do
        expect(described_class.call(broker: "zerodha", status: "TRIGGER PENDING")).to eq("trigger_pending")
      end

      it "maps OPEN PENDING to placed" do
        expect(described_class.call(broker: "zerodha", status: "OPEN PENDING")).to eq("placed")
      end

      it "maps VALIDATION PENDING to placed" do
        expect(described_class.call(broker: "zerodha", status: "VALIDATION PENDING")).to eq("placed")
      end

      it "maps PUT ORDER REQ RECEIVED to placed" do
        expect(described_class.call(broker: "zerodha", status: "PUT ORDER REQ RECEIVED")).to eq("placed")
      end

      it "maps AMO REQ RECEIVED to placed" do
        expect(described_class.call(broker: "zerodha", status: "AMO REQ RECEIVED")).to eq("placed")
      end

      it "handles lowercase status" do
        expect(described_class.call(broker: "zerodha", status: "complete")).to eq("completed")
      end

      it "returns pending for unknown status" do
        expect(described_class.call(broker: "zerodha", status: "UNKNOWN")).to eq("pending")
      end

      it "handles nil status" do
        expect(described_class.call(broker: "zerodha", status: nil)).to eq("pending")
      end
    end

    context "for unknown broker" do
      it "returns pending" do
        expect(described_class.call(broker: "unknown_broker", status: "OPEN")).to eq("pending")
      end
    end
  end
end
