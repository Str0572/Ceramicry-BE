# Ceramicry Backup & Disaster Recovery Procedure

## 1. PostgreSQL Database Backups
- Automated daily backups run at 2:00 AM via `DatabaseBackupJob` (configured in `config/recurring.yml`) using `pg_dump --format=custom --no-owner --no-privileges`.
- Backups are stored in `db/backups/ceramicry_<env>_<timestamp>.dump` (gitignored) and retained for `DB_BACKUP_RETENTION_DAYS` (default: 14 days).
- On-demand backup can be queued from ActiveAdmin -> **Security & Compliance -> System Health & Monitoring -> Queue Manual Database Backup**.

## 2. Recovery Procedure
1. Stop application web & SolidQueue worker processes to prevent writes during restore.
2. Take a safety snapshot of the current database before restoring.
3. Restore to a staging or target database using `pg_restore`:
   ```bash
   pg_restore --clean --if-exists --no-owner --no-privileges -d crockery_production db/backups/ceramicry_production_YYYYMMDD_HHMMSS.dump
   ```
4. Verify record counts (`Account`, `Product`, `Order`, `PaymentTransaction`, `CreditNote`) and run `bundle exec rails db:migrate:status`.

## 3. File Storage & Environment Secrets
- Product images, support attachments, return images, and proof-of-delivery uploads use ActiveStorage (`Cloudinary` in production, local `storage/` in dev/test). Enable Cloudinary versioning/backups on your Cloudinary account.
- Store `.env.production` / Render environment secrets (`JWT_SECRET_KEY`, `ACTIVE_RECORD_ENCRYPTION_*`, `CASHFREE_*`, `SHIPROCKET_*`, `RAILS_MASTER_KEY`) in an encrypted password manager or secrets vault—never commit them to Git.
- Test recovery quarterly by restoring the latest `.dump` into an isolated staging PostgreSQL database and running `/api/health`.
