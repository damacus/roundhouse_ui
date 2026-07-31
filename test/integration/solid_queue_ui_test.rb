require "test_helper"
require "roundhouse_ui/backends/solid_queue"

module RoundhouseUi
  # End-to-end: with the backend pointed at Solid Queue, the UI renders from
  # Solid Queue's tables and hides the sections Solid Queue doesn't have.
  class SolidQueueUiTest < ActionDispatch::IntegrationTest
    def setup
      [ ::SolidQueue::FailedExecution, ::SolidQueue::ScheduledExecution,
        ::SolidQueue::ReadyExecution, ::SolidQueue::Job,
        ::SolidQueue::Pause ].each(&:delete_all)
      @original_audit_adapter = RoundhouseUi.audit_adapter
      @original_backend = RoundhouseUi.backend
      RoundhouseUi.audit_adapter = nil
      RoundhouseUi.backend = Backends::SolidQueue.new
    end

    def teardown
      RoundhouseUi.audit_adapter = @original_audit_adapter
      RoundhouseUi.backend = @original_backend
    end

    def failed_job(klass:, queue: "default", error_class: "Boom")
      job = ::SolidQueue::Job.create!(class_name: klass, queue_name: queue,
                                      arguments: { "arguments" => [] }.to_json)
      ::SolidQueue::ReadyExecution.where(job_id: job.id).delete_all # drop auto-dispatch
      ::SolidQueue::FailedExecution.create!(job: job,
        error: { "exception_class" => error_class, "message" => "kaboom" })
    end

    def test_dashboard_renders_from_solid_queue
      get "/roundhouse"
      assert_response :success
      assert_match "Healthy", @response.body # composite health computed from SQ data
    end

    def test_nav_hides_sections_solid_queue_lacks
      get "/roundhouse"
      assert_response :success
      refute_match "/roundhouse/retries", @response.body # no retry set
      refute_match "/roundhouse/redis",   @response.body # not Redis-backed
      refute_match "/roundhouse/workers", @response.body # workers view deferred
      refute_match "/roundhouse/snapshots", @response.body
      assert_match "/roundhouse/busy",      @response.body
      assert_match "/roundhouse/dead",      @response.body
      assert_match "/roundhouse/scheduled", @response.body
    end

    def test_queue_page_keeps_native_controls_and_hides_snapshots
      job = ::SolidQueue::Job.create!(
        class_name: "EmailJob", queue_name: "mailers",
        arguments: { "arguments" => [] }.to_json
      )
      ::SolidQueue::ReadyExecution.find_or_create_by!(job: job, queue_name: "mailers")

      get "/roundhouse/queues"

      assert_response :success
      assert_match "Pause", @response.body
      assert_match "Clear ready jobs", @response.body
      assert_match "Clear ready jobs from “mailers”?", @response.body
      refute_match "/roundhouse/queues/mailers/snapshot", @response.body
    end

    def test_supported_mutation_succeeds_without_audit_or_redis
      post "/roundhouse/queues/mailers/pause"

      assert_response :redirect
      assert ::SolidQueue::Queue.new("mailers").paused?
      get "/roundhouse"
      refute_match "/roundhouse/audit", @response.body
      get "/roundhouse/audit"
      assert_response :not_found
    end

    def test_host_audit_adapter_receives_supported_mutation
      events = []
      adapter = Object.new
      adapter.define_singleton_method(:record) do |**event|
        events << event.transform_keys(&:to_s).merge("at" => Time.now.to_f)
      end
      adapter.define_singleton_method(:recent) { |_limit| events }
      RoundhouseUi.audit_adapter = adapter

      post "/roundhouse/queues/mailers/pause"

      assert_response :redirect
      assert_predicate events, :one?
      assert_equal "paused queue", events.first.fetch("action")
      assert_equal "mailers", events.first.fetch("target")

      get "/roundhouse"
      assert_match "/roundhouse/audit", @response.body
      get "/roundhouse/audit"
      assert_response :success
      assert_match "paused queue", @response.body
    end

    def test_scheduled_page_hides_enqueue_now_but_keeps_discard
      scheduled_at = 1.hour.from_now
      job = ::SolidQueue::Job.create!(
        class_name: "ReminderJob", queue_name: "default",
        arguments: { "arguments" => [] }.to_json,
        scheduled_at: scheduled_at
      )
      ::SolidQueue::ReadyExecution.where(job_id: job.id).delete_all
      ::SolidQueue::ScheduledExecution.find_or_create_by!(job: job, queue_name: "default") do |execution|
        execution.scheduled_at = scheduled_at
      end

      get "/roundhouse/scheduled"

      assert_response :success
      refute_match "Enqueue now", @response.body
      assert_match "Delete", @response.body
    end

    def test_unsupported_mutations_return_not_found_without_redis
      redis_calls = []
      sidekiq = Object.const_get(:Sidekiq) if Object.const_defined?(:Sidekiq)
      original = sidekiq&.method(:redis)
      sidekiq&.define_singleton_method(:redis) do |*|
        redis_calls << true
        raise "Redis must not be used by Solid Queue"
      end

      [
        [ "/roundhouse/queues/default/snapshot", {} ],
        [ "/roundhouse/snapshots/missing/restore", {} ],
        [ "/roundhouse/snapshots/missing/delete", {} ],
        [ "/roundhouse/scheduled/missing/enqueue", {} ],
        [ "/roundhouse/busy/missing/cancel", {} ],
        [ "/roundhouse/workers/quiet", { identity: "missing" } ],
        [ "/roundhouse/workers/stop", { identity: "missing" } ]
      ].each do |path, params|
        post path, params: params
        assert_response :not_found, path
      end

      assert_empty redis_calls
    ensure
      sidekiq&.define_singleton_method(:redis, original) if original
    end

    def test_dead_page_lists_solid_queue_failures
      failed_job(klass: "EmailJob", queue: "mailers", error_class: "Net::SMTPError")
      get "/roundhouse/dead"
      assert_response :success
      assert_match "EmailJob", @response.body
      assert_match "Net::SMTPError", @response.body
    end

    def test_errors_page_groups_solid_queue_failures
      failed_job(klass: "EmailJob", error_class: "Net::SMTPError")
      failed_job(klass: "EmailJob", error_class: "Net::SMTPError")
      get "/roundhouse/errors"
      assert_response :success
      assert_match "EmailJob", @response.body
      assert_match "1 issues", @response.body # two identical failures collapse to one
    end
  end
end
