require "test_helper"
require "roundhouse_ui/backends/solid_queue"

module RoundhouseUi
  module Backends
    # Exercises the Solid Queue adapter against real Solid Queue AR records in the
    # in-memory test DB (schema loaded in test_helper).
    class SolidQueueBackendTest < ActiveSupport::TestCase
      def setup
        [ ::SolidQueue::ClaimedExecution, ::SolidQueue::FailedExecution,
          ::SolidQueue::ScheduledExecution, ::SolidQueue::ReadyExecution,
          ::SolidQueue::Job, ::SolidQueue::Pause,
          ::SolidQueue::Process ].each(&:delete_all)
        @backend = SolidQueue.new
      end

      def make_job(klass: "HardJob", queue: "default", args: [ 1, "x" ], scheduled_at: nil)
        job = ::SolidQueue::Job.create!(class_name: klass, queue_name: queue,
                                        arguments: { "arguments" => args },
                                        scheduled_at: scheduled_at)
        # Solid Queue auto-dispatches an execution on create; drop it so each
        # test sets up exactly the execution state it's asserting on.
        ::SolidQueue::ReadyExecution.where(job_id: job.id).delete_all
        ::SolidQueue::ScheduledExecution.where(job_id: job.id).delete_all
        job
      end

      def test_capabilities_reflect_solid_queue
        assert @backend.supports?(:native_pause), "pause is native in Solid Queue"
        assert @backend.supports?(:dead)
        refute @backend.supports?(:retries), "Solid Queue has no retry set"
        refute @backend.supports?(:redis)
        refute @backend.supports?(:capsules)
      end

      def test_uses_the_dedicated_queue_database
        assert_equal "queue", ::SolidQueue::Record.connection_db_config.name
        refute ActiveRecord::Base.connection.data_source_exists?("solid_queue_jobs")
      end

      def test_action_capabilities_reflect_native_solid_queue_operations
        %i[queue_pause queue_clear failed_retry execution_discard].each do |capability|
          assert @backend.supports?(capability), "expected #{capability} support"
        end

        %i[scheduled_enqueue busy_cancel queue_snapshot audit_log worker_control].each do |capability|
          refute @backend.supports?(capability), "did not expect #{capability} support"
        end
      end

      def test_dead_set_wraps_failed_executions
        job = make_job(klass: "ChargeJob", queue: "billing")
        ::SolidQueue::FailedExecution.create!(job: job,
          error: { "exception_class" => "RuntimeError", "message" => "boom", "backtrace" => %w[a b] })

        set = @backend.dead_set
        assert_equal 1, set.size
        entry = set.first
        assert_equal "ChargeJob", entry.klass
        assert_equal "billing", entry.queue
        assert_equal [ 1, "x" ], entry.args
        assert_equal "RuntimeError", entry.item["error_class"]
        assert_equal "boom", entry.item["error_message"]
      end

      def test_find_job_by_id
        job = make_job
        ::SolidQueue::FailedExecution.create!(job: job, error: {})
        assert_equal "HardJob", @backend.dead_set.find_job(job.id.to_s).klass
        assert_nil @backend.dead_set.find_job("nope")
      end

      def test_scheduled_set_wraps_scheduled_executions
        job = make_job(klass: "ReportJob", scheduled_at: 1.hour.from_now)
        ::SolidQueue::ScheduledExecution.create!(job: job, queue_name: "default") # scheduled_at assumed from job

        set = @backend.scheduled_set
        assert_equal 1, set.size
        assert_equal "ReportJob", set.first.klass
      end

      def test_stats_synthesizes_counts
        failed_job = make_job
        ::SolidQueue::FailedExecution.create!(job: failed_job, error: {})
        ::SolidQueue::ReadyExecution.create!(job: make_job, queue_name: "default")

        s = @backend.stats
        assert_equal 1, s.failed
        assert_equal 1, s.dead_size      # dead == failed in Solid Queue
        assert_equal 1, s.enqueued
        assert_equal 0, s.retry_size     # no retry set
      end

      def test_retry_set_is_empty
        assert_equal 0, @backend.retry_set.size
      end

      def test_discard_removes_the_execution_and_its_job
        job = make_job
        execution = ::SolidQueue::FailedExecution.create!(job: job, error: {})

        @backend.dead_set.find_job(job.id.to_s).delete

        refute ::SolidQueue::FailedExecution.exists?(execution.id)
        refute ::SolidQueue::Job.exists?(job.id)
      end

      def test_failed_retry_uses_solid_queues_native_operation
        job = make_job
        execution = ::SolidQueue::FailedExecution.create!(job: job, error: {})

        @backend.dead_set.find_job(job.id.to_s).retry

        refute ::SolidQueue::FailedExecution.exists?(execution.id)
        assert ::SolidQueue::ReadyExecution.exists?(job_id: job.id)
      end

      def test_pause_and_resume_use_solid_queues_native_operations
        queue = ::SolidQueue::Queue.new("mailers")

        @backend.pause("mailers")
        assert queue.paused?

        @backend.resume("mailers")
        refute queue.paused?
      end

      def test_clear_removes_only_ready_jobs
        ready_job = make_job(queue: "mailers")
        ::SolidQueue::ReadyExecution.create!(job: ready_job, queue_name: "mailers")

        scheduled_job = make_job(queue: "mailers", scheduled_at: 1.hour.from_now)
        scheduled = ::SolidQueue::ScheduledExecution.create!(job: scheduled_job, queue_name: "mailers")

        failed_job = make_job(queue: "mailers")
        failed = ::SolidQueue::FailedExecution.create!(job: failed_job, error: {})

        process = ::SolidQueue::Process.create!(
          kind: "Worker", last_heartbeat_at: Time.current, pid: 123,
          hostname: "test", metadata: {}, name: "test-worker"
        )
        claimed_job = make_job(queue: "mailers")
        claimed = ::SolidQueue::ClaimedExecution.create!(job: claimed_job, process: process)

        @backend.queue("mailers").clear

        refute ::SolidQueue::Job.exists?(ready_job.id)
        assert ::SolidQueue::ScheduledExecution.exists?(scheduled.id)
        assert ::SolidQueue::FailedExecution.exists?(failed.id)
        assert ::SolidQueue::ClaimedExecution.exists?(claimed.id)
      end
    end
  end
end
