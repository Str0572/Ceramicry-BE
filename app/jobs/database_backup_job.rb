class DatabaseBackupJob < ApplicationJob
  queue_as :default

  def perform
    location = DatabaseBackupService.run!
    Rails.logger.info("[DatabaseBackupJob] backup stored at #{location}")
  rescue StandardError => e
    AlertService.notify(title: "Daily database backup failed", message: e.message, severity: "critical")
    raise
  end
end
