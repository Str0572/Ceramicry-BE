admin_email = ENV["ADMIN_EMAIL"].presence
admin_password = ENV["ADMIN_PASSWORD"].presence

if admin_email && admin_password
  AdminUser.find_or_create_by!(email: admin_email.downcase) do |admin|
    admin.password = admin_password
    admin.password_confirmation = admin_password
  end
elsif Rails.env.development? && AdminUser.none?
  generated_password = SecureRandom.base58(16)
  AdminUser.create!(
    email: "admin@ceramicry.local",
    password: generated_password,
    password_confirmation: generated_password
  )
end

[
  { name: "Dinnerware", description: "Plates, bowls, and other dinnerware items." },
  { name: "Drinkware", description: "Cups, mugs, and other drinkware items." },
  { name: "Serveware", description: "Serving dishes and platters." },
  { name: "Sets", description: "Coordinated sets of dinnerware." }
].each do |attrs|
  Category.find_or_create_by!(name: attrs[:name]) do |category|
    category.description = attrs[:description]
  end
end

BusinessSetting.current
LegalPage.seed_defaults!
RecommendationSection.seed_defaults!
