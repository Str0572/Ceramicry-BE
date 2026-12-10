# Ceramicry Backup & Disaster Recovery Procedure

## 1. PostgreSQL Database Backups
- Automated daily backups run at 2:00 AM via `DatabaseBackupJob` (configured in `config/recurring.yml`) using `pg_dump --format=custom --no-owner --no-privileges`. `pg_dump` is installed in the Docker image.
- Each dump is uploaded to an S3-compatible bucket (AWS S3 or Cloudflare R2) and deleted from the server, because Render's disk is wiped on every deploy. Objects older than `DB_BACKUP_RETENTION_DAYS` (default 14) are pruned.
- Required env vars: `BACKUP_S3_BUCKET`, `BACKUP_S3_ACCESS_KEY_ID`, `BACKUP_S3_SECRET_ACCESS_KEY`; optional `BACKUP_S3_REGION` (default `auto`), `BACKUP_S3_ENDPOINT` (R2: `https://<account_id>.r2.cloudflarestorage.com`), `BACKUP_S3_PREFIX` (default `db-backups/`).
- A failed backup sends an alert (email to `ALERT_EMAIL`, Slack if `SLACK_WEBHOOK_URL` is set).
- Also enable Render's managed Postgres backups (paid plans) as a second copy.
- On-demand backup can be queued from ActiveAdmin -> **Security & Compliance -> System Health & Monitoring -> Queue Manual Database Backup**.

## 2. Recovery Procedure
1. Stop application web & SolidQueue worker processes to prevent writes during restore.
2. Take a safety snapshot of the current database before restoring.
3. Restore to a staging or target database using `pg_restore`:
   ```bash
   aws s3 cp s3://$BACKUP_S3_BUCKET/db-backups/ceramicry_production_YYYYMMDD_HHMMSS.dump . [--endpoint-url $BACKUP_S3_ENDPOINT]
   pg_restore --clean --if-exists --no-owner --no-privileges -d crockery_production ceramicry_production_YYYYMMDD_HHMMSS.dump
   ```
4. Verify record counts (`Account`, `Product`, `Order`, `PaymentTransaction`, `CreditNote`) and run `bundle exec rails db:migrate:status`.

## 3. File Storage & Environment Secrets
- Product images, support attachments, return images, and proof-of-delivery uploads use ActiveStorage (`Cloudinary` in production, local `storage/` in dev/test). Enable Cloudinary versioning/backups on your Cloudinary account.
- Store `.env.production` / Render environment secrets (`JWT_SECRET_KEY`, `ACTIVE_RECORD_ENCRYPTION_*`, `CASHFREE_*`, `SHIPROCKET_*`, `RAILS_MASTER_KEY`) in an encrypted password manager or secrets vault—never commit them to Git.
- Test recovery quarterly by restoring the latest `.dump` into an isolated staging PostgreSQL database and running `/api/health`.
