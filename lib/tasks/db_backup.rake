namespace :db do
  desc "Create a PostgreSQL backup and upload it to the S3/R2 bucket (see DatabaseBackupService)"
  task backup: :environment do
    puts "Backup stored at: #{DatabaseBackupService.run!}"
  end
end
