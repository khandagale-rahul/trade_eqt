class AddTrailStepPercentageToStrategies < ActiveRecord::Migration[8.1]
  def change
    add_column :strategies, :trail_step_percentage, :decimal, precision: 5, scale: 2
  end
end
