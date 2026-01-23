# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# Create an initial admin user if it doesn't exist
user = User.find_or_initialize_by(email_address: "admin@example.com")

if user.new_record?
  user.full_name = "Admin User"
  user.password = "Admin@123"
  user.password_confirmation = "Admin@123"
  user.admin = true
  user.save!
  p "Created initial admin user with email '<admin@example.com>'"
end
