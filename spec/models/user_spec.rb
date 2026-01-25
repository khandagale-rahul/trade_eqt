require 'rails_helper'

RSpec.describe User, type: :model do
  describe 'associations' do
    it { should have_many(:sessions).dependent(:destroy) }
    it { should have_many(:api_configurations).dependent(:destroy) }
    it { should have_many(:screeners).dependent(:destroy) }
    it { should have_many(:strategies).dependent(:destroy) }
    it { should have_many(:notifications).dependent(:delete_all) }
  end

  describe 'validations' do
    subject { build(:user) }

    it { should validate_presence_of(:email_address) }
    it { should validate_uniqueness_of(:email_address).case_insensitive }
    it { should validate_presence_of(:full_name) }
    it { should have_secure_password }

    context 'email format' do
      it 'accepts valid email addresses' do
        valid_emails = [ 'user@example.com', 'test.user@example.co.uk', 'user+tag@example.com' ]
        valid_emails.each do |email|
          user = build(:user, email_address: email)
          expect(user).to be_valid
        end
      end

      it 'rejects invalid email addresses' do
        invalid_emails = [ 'invalid', 'user@', '@example.com', 'user @example.com' ]
        invalid_emails.each do |email|
          user = build(:user, email_address: email)
          expect(user).not_to be_valid
          expect(user.errors[:email_address]).to include('is invalid')
        end
      end
    end

    context 'email normalization' do
      it 'strips and downcases email addresses' do
        user = create(:user, email_address: '  USER@EXAMPLE.COM  ')
        expect(user.email_address).to eq('user@example.com')
      end
    end

    context 'password validation' do
      it 'requires minimum 8 characters' do
        user = build(:user, password: 'Short1!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must be at least 8 characters')
      end

      it 'requires at least one uppercase letter' do
        user = build(:user, password: 'lowercase123!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'requires at least one lowercase letter' do
        user = build(:user, password: 'UPPERCASE123!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'requires at least one number' do
        user = build(:user, password: 'NoNumberHere!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'requires at least one special character' do
        user = build(:user, password: 'NoSpecial123')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'accepts valid password' do
        user = build(:user, password: 'ValidPass123!')
        expect(user).to be_valid
      end

      it 'only validates password on creation or password change' do
        user = create(:user, password: 'ValidPass123!')
        user.full_name = 'New Name'
        expect(user).to be_valid
      end
    end
  end
end
