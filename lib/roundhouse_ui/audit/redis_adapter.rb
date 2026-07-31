require "json"

module RoundhouseUi
  module Audit
    class RedisAdapter
      KEY = "roundhouse:audit"
      MAX = 1_000

      def record(actor:, action:, target:)
        entry = JSON.dump("actor" => actor.to_s, "action" => action.to_s,
          "target" => target.to_s, "at" => Time.now.to_f)
        Sidekiq.redis do |connection|
          connection.call("LPUSH", KEY, entry)
          connection.call("LTRIM", KEY, 0, MAX - 1)
        end
      end

      def recent(limit = 200)
        Sidekiq.redis { |connection| connection.call("LRANGE", KEY, 0, limit - 1) }
          .map { |entry| JSON.parse(entry) }
      end
    end
  end
end
