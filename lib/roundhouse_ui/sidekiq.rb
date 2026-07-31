require "roundhouse_ui/core"

begin
  require "sidekiq/api"
rescue LoadError
  raise LoadError, 'Roundhouse Sidekiq support requires `gem "sidekiq"`; ' \
    'use `require "roundhouse_ui/solid_queue"` for Solid Queue'
end

require "roundhouse_ui/pause"
require "roundhouse_ui/fetch"
require "roundhouse_ui/snapshots"
require "roundhouse_ui/audit/redis_adapter"
require "roundhouse_ui/cancellation"
require "roundhouse_ui/cancel_middleware"
require "roundhouse_ui/duration_collector"
require "roundhouse_ui/backends/sidekiq"

module RoundhouseUi
  class << self
    attr_writer :snapshot_store

    def snapshot_store
      @snapshot_store ||= Snapshots::RedisStore.new
    end

    def cancelled?(jid)
      Cancellation.cancelled?(jid)
    end
  end

  self.backend = Backends::Sidekiq.new
  self.audit_adapter ||= Audit::RedisAdapter.new
end
