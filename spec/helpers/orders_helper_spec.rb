require "rails_helper"

RSpec.describe OrdersHelper, type: :helper do
  describe "#order_status_badge_class" do
    it "returns bg-secondary for pending" do
      expect(helper.order_status_badge_class("pending")).to eq("bg-secondary")
    end

    it "returns bg-primary for placed" do
      expect(helper.order_status_badge_class("placed")).to eq("bg-primary")
    end

    it "returns bg-info for open" do
      expect(helper.order_status_badge_class("open")).to eq("bg-info")
    end

    it "returns bg-warning for trigger_pending" do
      expect(helper.order_status_badge_class("trigger_pending")).to eq("bg-warning text-dark")
    end

    it "returns bg-success for completed" do
      expect(helper.order_status_badge_class("completed")).to eq("bg-success")
    end

    it "returns bg-danger for rejected" do
      expect(helper.order_status_badge_class("rejected")).to eq("bg-danger")
    end

    it "returns bg-dark for cancelled" do
      expect(helper.order_status_badge_class("cancelled")).to eq("bg-dark")
    end

    it "returns bg-secondary for unknown status" do
      expect(helper.order_status_badge_class("unknown")).to eq("bg-secondary")
    end
  end

  describe "#transaction_type_badge" do
    it "returns green BUY badge for buy orders" do
      order = build(:order, transaction_type: "buy")
      result = helper.transaction_type_badge(order)
      expect(result).to include("BUY")
      expect(result).to include("bg-success")
    end

    it "returns red SELL badge for sell orders" do
      order = build(:order, :sell)
      result = helper.transaction_type_badge(order)
      expect(result).to include("SELL")
      expect(result).to include("bg-danger")
    end
  end

  describe "#quantity_display" do
    it "shows filled/total format" do
      order = build(:order, filled_quantity: 5, quantity: 10)
      expect(helper.quantity_display(order)).to eq("5/10")
    end

    it "defaults filled_quantity to 0 when nil" do
      order = build(:order, filled_quantity: nil, quantity: 10)
      expect(helper.quantity_display(order)).to eq("0/10")
    end
  end

  describe "#pnl_display" do
    it "returns dash when no paired order" do
      order = build(:order)
      allow(order).to receive(:realized_pnl).and_return(nil)
      expect(helper.pnl_display(order)).to eq("-")
    end

    it "shows positive P&L in green" do
      order = build(:order)
      allow(order).to receive(:realized_pnl).and_return(150.50)
      result = helper.pnl_display(order)
      expect(result).to include("text-success")
      expect(result).to include("+150.50")
    end

    it "shows negative P&L in red" do
      order = build(:order)
      allow(order).to receive(:realized_pnl).and_return(-75.25)
      result = helper.pnl_display(order)
      expect(result).to include("text-danger")
      expect(result).to include("-75.25")
    end

    it "shows zero P&L in green" do
      order = build(:order)
      allow(order).to receive(:realized_pnl).and_return(0)
      result = helper.pnl_display(order)
      expect(result).to include("text-success")
      expect(result).to include("+0.00")
    end
  end

  describe "#order_time_display" do
    it "shows placed_at time in HH:MM:SS format" do
      order = build(:order, placed_at: Time.zone.parse("2026-02-08 10:30:45"))
      expect(helper.order_time_display(order)).to eq("10:30:45")
    end

    it "falls back to created_at when placed_at is nil" do
      order = build(:order, placed_at: nil, created_at: Time.zone.parse("2026-02-08 09:15:30"))
      expect(helper.order_time_display(order)).to eq("09:15:30")
    end
  end

  describe "#price_display" do
    it "formats positive price with 2 decimal places" do
      expect(helper.price_display(100.5)).to eq("100.50")
    end

    it "returns dash for nil price" do
      expect(helper.price_display(nil)).to eq("-")
    end

    it "returns dash for zero price" do
      expect(helper.price_display(0)).to eq("-")
    end
  end
end
