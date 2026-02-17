class AddEmailVerificationToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :email_verified, :boolean, default: false, null: false

    reversible do |dir|
      dir.up { User.update_all(email_verified: true) }
    end
  end
end
