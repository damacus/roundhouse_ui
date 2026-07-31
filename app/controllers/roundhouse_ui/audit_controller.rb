module RoundhouseUi
  class AuditController < ApplicationController
    before_action -> { require_capability!(:audit_log) }

    def index
      @entries = RoundhouseUi::Audit.recent
    end
  end
end
