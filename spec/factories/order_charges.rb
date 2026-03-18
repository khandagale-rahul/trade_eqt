FactoryBot.define do
  factory :order_charge, class: "Orders::Charge" do
    association :order

    brokerage                { 20.0 }
    transaction_tax          { 12.5 }
    transaction_tax_type     { "stt" }
    exchange_turnover_charge { 3.25 }
    sebi_turnover_charge     { 0.01 }
    clearing_charge          { 0.0 }
    stamp_duty               { 1.5 }
    gst_igst                 { 0.0 }
    gst_cgst                 { 2.0 }
    gst_sgst                 { 2.0 }
    gst_total                { 4.0 }
    total                    { 41.26 }
    broker_data              { {} }

    trait :ctt do
      transaction_tax_type { "ctt" }
    end
  end
end
