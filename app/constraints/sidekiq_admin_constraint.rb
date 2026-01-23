class SidekiqAdminConstraint
  def matches?(request)
    return false unless request.cookie_jar.signed[:session_id]

    session = Session.find_by(id: request.cookie_jar.signed[:session_id])
    return false unless session

    user = session&.user
    user && user.admin?
  end
end
