class CreatePageVisits < ActiveRecord::Migration[8.1]
  def change
    create_table :page_visits do |t|
      t.string  :path,       null: false
      t.string  :ip_address
      t.string  :user_agent
      t.string  :referrer
      t.bigint  :user_id
      t.bigint  :session_id

      t.timestamps
    end

    add_index :page_visits, :created_at
    add_index :page_visits, :path
    add_index :page_visits, :ip_address
    add_index :page_visits, :user_id
  end
end
