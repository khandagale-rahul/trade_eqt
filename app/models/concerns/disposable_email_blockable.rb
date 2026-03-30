module DisposableEmailBlockable
  extend ActiveSupport::Concern

  BLOCKED_DOMAINS = begin
    path = Rails.root.join("config", "disposable_email_domains.yml")
    raise "Disposable email blocklist not found at #{path}" unless path.exist?
    domains = YAML.safe_load_file(path).fetch("disposable_domains", [])
    Set.new(domains).freeze
  end

  included do
    validate :email_domain_not_disposable, if: -> { email_address.present? }
  end

  private

  def email_domain_not_disposable
    domain = email_address.split("@").last&.downcase
    return unless domain

    if BLOCKED_DOMAINS.include?(domain)
      errors.add(:email_address, "is a disposable email address and cannot be used to sign up")
    end
  end
end
