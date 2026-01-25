class AddTelegramFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :telegram_notification_enabled, :boolean, default: false, null: false
    add_column :users, :telegram_chat_id, :string
    add_column :users, :telegram_connect_token, :string
    add_index :users, :telegram_connect_token, unique: true
  end
end
