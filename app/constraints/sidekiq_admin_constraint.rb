class SidekiqAdminConstraint
  def matches?(request)
    user = Current.session&.user
    user&.admin?
  end
end
