require "test_helper"

module RoundhouseUi
  module Backends
    class SidekiqBackendTest < ActiveSupport::TestCase
      def test_action_capabilities_preserve_existing_sidekiq_operations
        backend = Sidekiq.new

        %i[
          queue_pause queue_clear failed_retry execution_discard
          scheduled_enqueue busy_cancel queue_snapshot audit_log worker_control
        ].each do |capability|
          assert backend.supports?(capability), "expected #{capability} support"
        end
      end
    end
  end
end
