class CreateNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :recipient, polymorphic: true
      t.references :notifiable, polymorphic: true, null: false
      t.string :type, null: false
      t.text :message
      t.string :status

      t.timestamps
    end
  end
end
