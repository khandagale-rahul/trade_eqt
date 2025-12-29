class CreateApiConfigurations < ActiveRecord::Migration[8.1]
  def change
    create_table :api_configurations do |t|
      t.references :user, foreign_key: true, null: false
      t.integer :api_name, null: false, index: true
      t.string :api_key, null: false
      t.string :api_secret, null: false
      t.string :access_token
      t.datetime :oauth_authorized_at
      t.string :oauth_state
      t.string :postback_url
      t.string :redirect_uri
      t.datetime :token_expires_at

      t.timestamps
    end

    add_index :api_configurations, [ :user_id, :api_name ], unique: true
  end
end
