module PublicIdentifiable
  extend ActiveSupport::Concern

  included do
    after_initialize :generate_public_uid, if: :new_record?
    validates :public_uid, presence: true, uniqueness: true
  end

  def to_param
    public_uid
  end

  class_methods do
    def find_by_public_uid!(uid)
      find_by!(public_uid: uid)
    end
  end

  private

  def generate_public_uid
    return if public_uid.present?

    loop do
      self.public_uid = SecureRandom.hex(8)
      break unless self.class.exists?(public_uid: public_uid)
    end
  end
end
