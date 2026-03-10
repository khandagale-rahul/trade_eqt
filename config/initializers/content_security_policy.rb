# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self, :https
    policy.font_src    :self, :https, :data
    policy.img_src     :self, :https, :data
    policy.object_src  :none
    policy.script_src  :self, :https
    policy.worker_src  :self, :blob
    policy.style_src   :self, :https, :unsafe_inline
    policy.frame_ancestors :none
    policy.base_uri    :self
    policy.form_action :self, "https://kite.zerodha.com", "https://t.me"
  end

  # Use session-scoped nonces so they remain consistent across Turbo Drive navigations.
  # Per-request nonces break Turbo because the browser enforces the initial page's CSP nonce,
  # but Turbo replaces the <meta name="csp-nonce"> during head merge with the new request's nonce.
  config.content_security_policy_nonce_generator = ->(request) {
    request.session[:csp_nonce] ||= SecureRandom.base64(16)
  }
  config.content_security_policy_nonce_directives = %w[script-src]

  # Report violations without enforcing the policy initially (can be changed to false in production)
  config.content_security_policy_report_only = false
end
