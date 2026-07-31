source "https://rubygems.org"

# Specify your gem's dependencies in roundhouse_ui.gemspec.
gemspec

# Sidekiq is an optional host dependency, declared here for development/tests.
# CI overrides the version to exercise the supported range.
gem "sidekiq", ENV.fetch("SIDEKIQ_VERSION", ">= 6.5")

gem "puma"

gem "propshaft"

# Solid Queue is a soft/optional backend — only needed to exercise the Solid Queue
# adapter in tests, so it lives here, not in the gemspec runtime deps.
group :test do
  # CI matrix varies the Solid Queue version via SOLID_QUEUE_VERSION (see ci.yml);
  # unset locally, so it resolves to the latest.
  if (sq_version = ENV["SOLID_QUEUE_VERSION"])
    gem "solid_queue", sq_version
  else
    gem "solid_queue"
  end
  gem "sqlite3"
end

# Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
gem "rubocop-rails-omakase", require: false

# Start debugger with binding.b [https://github.com/ruby/debug]
# gem "debug", ">= 1.0.0"
