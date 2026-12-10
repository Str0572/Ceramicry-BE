require "open3"
require "fileutils"

# pg_dump -> local temp file -> S3-compatible bucket (AWS S3 or Cloudflare R2).
# Render's disk is wiped on every deploy/restart, so a backup only counts once it is off the server.
#
# Env: BACKUP_S3_BUCKET, BACKUP_S3_ACCESS_KEY_ID, BACKUP_S3_SECRET_ACCESS_KEY,
#      BACKUP_S3_REGION (default "auto"), BACKUP_S3_ENDPOINT (R2: https://<account>.r2.cloudflarestorage.com),
#      BACKUP_S3_PREFIX (default "db-backups/"), DB_BACKUP_RETENTION_DAYS (default 14)
class DatabaseBackupService
  class BackupError < StandardError; end

  def self.run!
    new.run!
  end

  def run!
    file = dump!
    key = upload!(file)
    prune_remote!
    key || file.to_s
  ensure
    File.delete(file) if key && file && File.exist?(file)
  end

  private

  def dump!
    dir = Rails.root.join("tmp", "backups")
    FileUtils.mkdir_p(dir)
    file = dir.join("ceramicry_#{Rails.env}_#{Time.current.strftime('%Y%m%d_%H%M%S')}.dump")

    env, args = connection_args
    _out, err, status = Open3.capture3(env, "pg_dump", "--format=custom", "--no-owner", "--no-privileges", "--file=#{file}", *args)
    raise BackupError, "pg_dump failed: #{err.to_s.truncate(500)}" unless status.success?

    file
  rescue Errno::ENOENT
    raise BackupError, "pg_dump is not installed in this container"
  end

  # Credentials go through PG* environment variables, never the command line (visible in `ps`).
  def connection_args
    cfg = ActiveRecord::Base.connection_db_config.configuration_hash
    if cfg[:url].present?
      uri = URI.parse(cfg[:url])
      env = { "PGPASSWORD" => CGI.unescape(uri.password.to_s) }
      args = [ "--host=#{uri.host}", "--port=#{uri.port || 5432}", "--username=#{CGI.unescape(uri.user.to_s)}", uri.path.delete_prefix("/") ]
    else
      env = { "PGPASSWORD" => cfg[:password].to_s }
      args = [ "--host=#{cfg[:host] || 'localhost'}", "--port=#{cfg[:port] || 5432}" ]
      args << "--username=#{cfg[:username]}" if cfg[:username].present?
      args << cfg[:database].to_s
    end
    [ env, args ]
  end

  def bucket
    ENV["BACKUP_S3_BUCKET"].presence
  end

  def prefix
    ENV.fetch("BACKUP_S3_PREFIX", "db-backups/")
  end

  def client
    @client ||= begin
      require "aws-sdk-s3"
      options = {
        region: ENV.fetch("BACKUP_S3_REGION", "auto"),
        access_key_id: ENV["BACKUP_S3_ACCESS_KEY_ID"],
        secret_access_key: ENV["BACKUP_S3_SECRET_ACCESS_KEY"]
      }
      options[:endpoint] = ENV["BACKUP_S3_ENDPOINT"] if ENV["BACKUP_S3_ENDPOINT"].present?
      Aws::S3::Client.new(**options)
    end
  end

  def upload!(file)
    unless bucket
      Rails.logger.warn("[Backup] BACKUP_S3_BUCKET not set; backup kept only at #{file} (lost on redeploy)")
      return nil
    end

    key = "#{prefix}#{File.basename(file)}"
    File.open(file, "rb") do |io|
      params = { bucket: bucket, key: key, body: io }
      params[:server_side_encryption] = "AES256" if ENV["BACKUP_S3_ENDPOINT"].blank?
      client.put_object(**params)
    end
    key
  end

  def prune_remote!
    return unless bucket

    cutoff = ENV.fetch("DB_BACKUP_RETENTION_DAYS", 14).to_i.days.ago
    client.list_objects_v2(bucket: bucket, prefix: prefix).each do |page|
      old = page.contents.select { |obj| obj.last_modified < cutoff }.map { |obj| { key: obj.key } }
      client.delete_objects(bucket: bucket, delete: { objects: old }) if old.any?
    end
  end
end
