require "minitest/autorun"
require "open3"
require "rbconfig"

class SolidQueueEntrypointTest < Minitest::Test
  def setup
    skip "requires the Solid Queue-only bundle" if Gem.loaded_specs.key?("sidekiq")
  end

  def test_boots_without_sidekiq_redis_or_network_access
    script = <<~'RUBY'
      require "bundler/setup"
      require "socket"

      class << TCPSocket
        def new(*)
          raise "unexpected network connection"
        end
      end

      require "roundhouse_ui/solid_queue"

      raise "Sidekiq constant loaded" if defined?(Sidekiq)
      raise "Sidekiq gem resolved" if Gem.loaded_specs.key?("sidekiq")
      raise "Redis client resolved" if Gem.loaded_specs.key?("redis-client")
      raise "Sidekiq feature loaded" if $LOADED_FEATURES.any? { |path| path.include?("/sidekiq") }
      raise "wrong backend" unless RoundhouseUi.backend.is_a?(RoundhouseUi::Backends::SolidQueue)
    RUBY

    _stdout, stderr, status = Open3.capture3(
      RbConfig.ruby, "-I#{File.expand_path("../../lib", __dir__)}", "-e", script
    )

    assert status.success?, stderr
  end

  def test_sidekiq_entrypoint_explains_the_missing_host_dependency
    _stdout, stderr, status = Open3.capture3(
      RbConfig.ruby, "-I#{File.expand_path("../../lib", __dir__)}",
      "-e", 'require "bundler/setup"; require "roundhouse_ui/sidekiq"'
    )

    refute status.success?
    assert_includes stderr, 'gem "sidekiq"'
    assert_includes stderr, 'require "roundhouse_ui/solid_queue"'
  end
end
