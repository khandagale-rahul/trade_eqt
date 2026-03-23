require "rails_helper"

RSpec.describe PublicIdentifiable, type: :model do
  # Use Screener as a representative model
  subject(:record) { build(:screener) }

  describe "auto-generation" do
    it "generates a public_uid on create" do
      record.save!
      expect(record.public_uid).to be_present
    end

    it "generates a 16-character hex string" do
      record.save!
      expect(record.public_uid).to match(/\A[0-9a-f]{16}\z/)
    end

    it "does not overwrite an existing public_uid on update" do
      record.save!
      original_uid = record.public_uid
      record.update!(name: "Updated name")
      expect(record.public_uid).to eq(original_uid)
    end
  end

  describe "#to_param" do
    it "returns the public_uid" do
      record.save!
      expect(record.to_param).to eq(record.public_uid)
    end
  end

  describe ".find_by_public_uid!" do
    it "finds the record by public_uid" do
      record.save!
      found = Screener.find_by_public_uid!(record.public_uid)
      expect(found).to eq(record)
    end

    it "raises ActiveRecord::RecordNotFound for an unknown uid" do
      expect { Screener.find_by_public_uid!("nonexistent123456") }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "uniqueness" do
    it "rejects duplicate public_uid at the database level" do
      record.save!
      duplicate = build(:screener, public_uid: record.public_uid)
      expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
