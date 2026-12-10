class ApplicationJob < ActiveJob::Base
  # Jobs enqueued inside a database transaction only run after it commits,
  # so they never see half-written orders, refunds or payments.
  self.enqueue_after_transaction_commit = true

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
