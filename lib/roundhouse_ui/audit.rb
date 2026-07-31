module RoundhouseUi
  # Backend-neutral facade for an optional host-provided audit adapter.
  module Audit
    module_function

    def record(actor:, action:, target:)
      RoundhouseUi.audit_adapter&.record(actor: actor, action: action, target: target)
    end

    def recent(limit = 200)
      RoundhouseUi.audit_adapter&.recent(limit) || []
    end
  end
end
