require 'rails_helper'

RSpec.describe PasswordsMailer, type: :mailer do
  describe '#reset' do
    let(:user) { create(:user) }
    let(:mail) { described_class.reset(user) }

    it "sends to the user's email" do
      expect(mail.to).to eq([ user.email_address ])
    end

    it "has the correct subject" do
      expect(mail.subject).to eq("Reset your password")
    end

    it "includes the reset link" do
      expect(mail.body.encoded).to include("passwords/")
      expect(mail.body.encoded).to include("/edit")
    end

    it "includes the user's name" do
      expect(mail.body.encoded).to include(user.full_name)
    end
  end
end
