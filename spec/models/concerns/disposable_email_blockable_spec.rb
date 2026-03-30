require "rails_helper"

RSpec.describe DisposableEmailBlockable, type: :model do
  subject(:user) { build(:user) }

  describe "email domain validation" do
    context "with a legitimate email domain" do
      it "is valid with a gmail address" do
        user.email_address = "alice@gmail.com"
        expect(user).to be_valid
      end

      it "is valid with a custom domain" do
        user.email_address = "alice@mycompany.io"
        expect(user).to be_valid
      end

      it "is valid with the factory default (example.com)" do
        expect(user).to be_valid
      end
    end

    context "with a known disposable domain" do
      it "is invalid and adds an error for mailinator.com" do
        user.email_address = "alice@mailinator.com"
        expect(user).not_to be_valid
        expect(user.errors[:email_address]).to include(
          "is a disposable email address and cannot be used to sign up"
        )
      end

      it "is invalid for guerrillamail.com" do
        user.email_address = "alice@guerrillamail.com"
        expect(user).not_to be_valid
      end

      it "is invalid for yopmail.com" do
        user.email_address = "alice@yopmail.com"
        expect(user).not_to be_valid
      end

      it "is invalid for 10minutemail.com" do
        user.email_address = "alice@10minutemail.com"
        expect(user).not_to be_valid
      end

      it "is invalid for denipl.net" do
        user.email_address = "alice@denipl.net"
        expect(user).not_to be_valid
      end

      it "is invalid regardless of domain case (e.g. MAILINATOR.COM)" do
        user.email_address = "alice@MAILINATOR.COM"
        expect(user).not_to be_valid
      end

      # Subdomains of blocked domains (e.g. sub.mailinator.com) are NOT blocked —
      # the check matches only the exact domain after '@'. This is intentional; blocking
      # all subdomains would require suffix matching and is not implemented.
      it "does not block a subdomain of a blocked domain" do
        user.email_address = "alice@sub.mailinator.com"
        expect(user).to be_valid
      end
    end

    context "with blank email" do
      it "does not add a disposable error (presence validator handles blank)" do
        user.email_address = ""
        user.valid?
        expect(user.errors[:email_address]).not_to include(
          "is a disposable email address and cannot be used to sign up"
        )
      end
    end
  end

  describe "BLOCKED_DOMAINS constant" do
    it "is a Set" do
      expect(DisposableEmailBlockable::BLOCKED_DOMAINS).to be_a(Set)
    end

    it "is frozen" do
      expect(DisposableEmailBlockable::BLOCKED_DOMAINS).to be_frozen
    end

    it "contains at least 100 domains" do
      expect(DisposableEmailBlockable::BLOCKED_DOMAINS.size).to be >= 100
    end

    it "includes denipl.net" do
      expect(DisposableEmailBlockable::BLOCKED_DOMAINS).to include("denipl.net")
    end
  end

  describe "OAuth path (find_or_create_from_oauth)" do
    let(:auth) do
      double(
        provider: "google_oauth2",
        uid: "uid_disposable_123",
        info: double(email: "bob@mailinator.com", name: "Bob Test")
      )
    end

    it "raises ActiveRecord::RecordInvalid for a disposable OAuth email" do
      expect { User.find_or_create_from_oauth(auth) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "does not create a user record" do
      suppress(ActiveRecord::RecordInvalid) { User.find_or_create_from_oauth(auth) }
      expect(User.find_by(email_address: "bob@mailinator.com")).to be_nil
    end
  end
end
