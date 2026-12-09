require "open3"
require "fileutils"

namespace :db do
  desc "Create a compressed PostgreSQL backup and prune expired backups"
  task backup: :environment do
    backup_dir = Rails.root.join("db", "backups")
    FileUtils.mkdir_p(backup_dir)

    timestamp = Time.current.strftime("%Y%m%d_%H%M%S")
    output_file = backup_dir.join("ceramicry_#{Rails.env}_#{timestamp}.dump")

    db_config = ActiveRecord::Base.connection_db_config.configuration_hash
    env_vars = {}

    cmd = ["pg_dump", "--format=custom", "--no-owner", "--no-privileges", "--file=#{output_file}"]
    if db_config[:url].present?
      cmd << db_config[:url]
    else
      env_vars["PGPASSWORD"] = db_config[:password].to_s if db_config[:password].present?
      cmd.push("--host=#{db_config[:host] || 'localhost'}")
      cmd.push("--port=#{db_config[:port] || 5432}")
      cmd.push("--username=#{db_config[:username]}") if db_config[:username].present?
      cmd << db_config[:database].to_s
    end

    _stdout, stderr, status = Open3.capture3(env_vars, *cmd)
    raise "Database backup failed: #{stderr}" unless status.success?

    retention_days = ENV.fetch("DB_BACKUP_RETENTION_DAYS", 14).to_i
    cutoff = retention_days.days.ago
    Dir.glob(backup_dir.join("ceramicry_*.dump")).each do |file|
      File.delete(file) if File.mtime(file) < cutoff
    end

    puts "Backup created: #{output_file}"
  end
end
