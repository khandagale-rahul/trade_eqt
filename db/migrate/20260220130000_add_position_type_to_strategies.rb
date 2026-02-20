class AddPositionTypeToStrategies < ActiveRecord::Migration[8.1]
  def change
    add_column :strategies, :position_type, :integer, default: 1, null: false
  end
end
