require "roundhouse_ui/core"
require "active_record"

begin
  require "solid_queue"
rescue LoadError
  raise LoadError, 'Roundhouse Solid Queue support requires `gem "solid_queue"`; ' \
    'use `require "roundhouse_ui/sidekiq"` for Sidekiq'
end

require "roundhouse_ui/backends/solid_queue"

RoundhouseUi.backend = RoundhouseUi::Backends::SolidQueue.new
