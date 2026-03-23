class AddSubscriptionsCountToPlans < ActiveRecord::Migration[8.1]
  def change
    add_column :plans, :subscriptions_count, :integer, default: 0, null: false

    # Backfill existing counts
    reversible do |dir|
      dir.up do
        execute <<~SQL
          UPDATE plans
          SET subscriptions_count = (
            SELECT COUNT(*) FROM subscriptions WHERE subscriptions.plan_id = plans.id
          )
        SQL
      end
    end
  end
end
