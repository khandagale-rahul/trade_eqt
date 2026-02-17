require 'rails_helper'

RSpec.describe RegistrationsMailer, type: :mailer do
  describe '#verify_email' do
    let(:user) { create(:user, :unverified) }
    let(:mail) { described_class.verify_email(user) }

    it "sends to the user's email" do
      expect(mail.to).to eq([ user.email_address ])
    end

    it "has the correct subject" do
      expect(mail.subject).to eq("Verify your email address")
    end

    it "includes the verification link" do
      expect(mail.body.encoded).to include("registrations/verify?token=")
    end

    it "includes the user's name" do
      expect(mail.body.encoded).to include(user.full_name)
    end
  end
end
