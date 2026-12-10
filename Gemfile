source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.0"
# Use pg as the database for Active Record
gem "pg"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
# gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.18"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", ">= 2.0.3"

# Use Rack CORS for handling Cross-Origin Resource Sharing (CORS), making cross-origin Ajax possible
gem "rack-cors"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Checks Gemfile.lock against known CVEs
  gem "bundler-audit", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

gem "active_model_serializers"
gem "jwt"
gem "activeadmin"
gem "devise"
gem "sass-rails"
gem "sprockets"
gem "arctic_admin"
gem "dotenv-rails", groups: [ :development, :test ]
gem "kaminari"
gem "activeadmin_addons"
gem "chartkick"
gem "groupdate"
gem "roo"
gem "roo-xls"
gem "httparty"
# gem 'delhivery'
gem "acts_as_paranoid"
gem "cloudinary"
gem "rack-attack"
gem "solid_cache"
gem "solid_queue"
gem "prawn", "~> 2.4"
gem "prawn-table", "~> 0.2.2"
gem "matrix"

# Error tracking (active only when SENTRY_DSN is set)
gem "sentry-ruby"
gem "sentry-rails"

# Off-site database backups to S3 / Cloudflare R2
gem "aws-sdk-s3", require: false

# json 3.x drops options that sprockets 4.2 still passes; stay on the patched 2.x line
gem "json", "~> 2.15"
