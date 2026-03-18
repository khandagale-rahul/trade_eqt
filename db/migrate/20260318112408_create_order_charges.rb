class CreateOrderCharges < ActiveRecord::Migration[8.1]
  def change
    create_table :order_charges do |t|
      t.references :order, null: false, foreign_key: true, index: { unique: true }

      # Brokerage
      t.decimal :brokerage,                precision: 12, scale: 4, null: false, default: 0

      # Statutory/regulatory charges (SEBI-mandated, broker-agnostic)
      t.decimal :transaction_tax,          precision: 12, scale: 4, null: false, default: 0
      t.string  :transaction_tax_type,     null: false
      t.decimal :exchange_turnover_charge, precision: 12, scale: 4, null: false, default: 0
      t.decimal :sebi_turnover_charge,     precision: 12, scale: 4, null: false, default: 0
      t.decimal :clearing_charge,          precision: 12, scale: 4, null: false, default: 0
      t.decimal :stamp_duty,               precision: 12, scale: 4, null: false, default: 0

      # GST components
      t.decimal :gst_igst,                 precision: 12, scale: 4, null: false, default: 0
      t.decimal :gst_cgst,                 precision: 12, scale: 4, null: false, default: 0
      t.decimal :gst_sgst,                 precision: 12, scale: 4, null: false, default: 0
      t.decimal :gst_total,                precision: 12, scale: 4, null: false, default: 0

      # Total and raw broker response
      t.decimal :total,                    precision: 12, scale: 4, null: false, default: 0
      t.jsonb   :broker_data,              default: {}

      t.timestamps
    end
  end
end
