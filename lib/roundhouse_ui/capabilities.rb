module RoundhouseUi
  module Capabilities
    ALL_ACTIONS = %i[
      queue_pause queue_clear failed_retry execution_discard scheduled_enqueue
      busy_cancel queue_snapshot audit_log worker_control
    ].freeze
  end
end
