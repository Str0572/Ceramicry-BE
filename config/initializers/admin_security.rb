Warden::Manager.after_authentication do |user, auth, opts|
  next unless user.is_a?(AdminUser)

  req = auth.request
  user.record_successful_login!(ip: req.remote_ip, user_agent: req.user_agent.to_s.truncate(200))
  AuditLog.record!(
    action: "admin_login",
    resource: user,
    actor: user,
    ip_address: req.remote_ip,
    after_data: { email: user.email }
  )
end

Warden::Manager.before_failure do |env, opts|
  next unless opts[:scope] == :admin_user

  req = ActionDispatch::Request.new(env)
  email = req.params.dig("admin_user", "email").to_s.strip.downcase
  next if email.blank?

  admin = AdminUser.find_by(email: email)
  if admin
    admin.record_failed_login!(ip: req.remote_ip, user_agent: req.user_agent.to_s.truncate(200), reason: "Invalid credentials")
  else
    AdminLoginHistory.create!(
      email: email,
      ip_address: req.remote_ip,
      user_agent: req.user_agent.to_s.truncate(200),
      status: "failed",
      suspicious: true,
      failure_reason: "Unknown admin email",
      logged_in_at: Time.current
    )
  end
end
