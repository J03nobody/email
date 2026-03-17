# Self-Hosted Email Server

A fully portable, privacy-first email stack built with Docker Compose.
Runs on **Google Cloud** or any **private server** — zero lock-in.

## Stack

| Component | Role |
|-----------|------|
| **Postfix** | SMTP — receive & send email |
| **Dovecot** | IMAP/POP3 — store & serve mail to clients |
| **Rspamd** | Spam filtering + DKIM signing |
| **Redis** | Rspamd backend (rate-limiting, Bayes) |
| **Roundcube** | Webmail UI (like Gmail in your browser) |
| **Nginx** | HTTPS reverse proxy for webmail |

## Quick Start

### 1. Clone & configure

```bash
git clone <this-repo> email
cd email
cp .env.example .env
# Edit .env — set MAIL_DOMAIN and MAIL_HOSTNAME
nano .env
```

### 2. Get SSL certificates

```bash
# Option A: Let's Encrypt (server must be reachable on port 80)
certbot certonly --standalone -d mail.example.com
cp /etc/letsencrypt/live/mail.example.com/fullchain.pem data/ssl/
cp /etc/letsencrypt/live/mail.example.com/privkey.pem   data/ssl/

# Option B: Self-signed (testing only)
mkdir -p data/ssl
openssl req -x509 -newkey rsa:4096 -keyout data/ssl/privkey.pem \
  -out data/ssl/fullchain.pem -sha256 -days 365 -nodes \
  -subj '/CN=mail.example.com'
```

### 3. Generate DKIM key

```bash
bash scripts/gen-dkim.sh
# → Prints the DNS TXT record to add at your registrar
```

### 4. Run setup

```bash
bash scripts/setup.sh
```

### 5. Add your first email user

```bash
bash scripts/add-user.sh admin@example.com
```

### 6. Open webmail

Navigate to `https://mail.example.com` and log in.

---

## DNS Records

Add these at your domain registrar (Cloudflare recommended):

```
A     mail.example.com        <server IP>
MX    example.com             mail.example.com    (priority 10)
TXT   example.com             "v=spf1 mx ~all"
TXT   mail._domainkey.example.com    "v=DKIM1; k=rsa; p=<key from gen-dkim.sh>"
TXT   _dmarc.example.com      "v=DMARC1; p=quarantine; rua=mailto:admin@example.com"
PTR   <server IP>             mail.example.com    (set in GCloud console)
```

> **Important for GCloud:** Port 25 is blocked by default. File a support request
> at console.cloud.google.com → Support → Request quota → "Sending email on port 25".
> Ports 587/465 work without any request.

---

## Deploy to Google Cloud

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Fill in terraform.tfvars

terraform init
terraform plan
terraform apply
```

The VM is created with Docker pre-installed. SSH in and follow steps above.

---

## Move to a Private Server

Since everything runs in Docker Compose, moving is:

```bash
# 1. Backup on old server
bash scripts/backup.sh

# 2. Copy archive to new server
scp backups/mail_backup_*.tar.gz user@new-server:/home/user/

# 3. On new server
tar -xzf mail_backup_*.tar.gz
docker compose up -d
```

Update your DNS A record to point to the new server IP — that's it.

---

## Management Commands

```bash
# Add user
bash scripts/add-user.sh user@example.com

# Remove user
bash scripts/remove-user.sh user@example.com

# Rotate DKIM key
bash scripts/gen-dkim.sh example.com mail2

# Renew SSL (add to monthly cron)
bash scripts/renew-ssl.sh

# Backup
bash scripts/backup.sh

# View logs
docker compose logs -f postfix
docker compose logs -f dovecot
docker compose logs -f rspamd

# Mail queue
docker exec postfix mailq
docker exec postfix postsuper -d ALL   # flush queue
```

---

## Webmail (Roundcube)

Access at `https://mail.yourdomain.com`
- Full email client — read, compose, search, folders
- Manage server-side filters (Sieve) via Settings → Filters
- Spam training — mark messages as Junk to train Rspamd Bayes filter

---

## Email Clients (IMAP/SMTP)

| Setting | Value |
|---------|-------|
| IMAP server | mail.example.com |
| IMAP port | 993 (SSL/TLS) |
| SMTP server | mail.example.com |
| SMTP port | 587 (STARTTLS) or 465 (SSL) |
| Username | full email address |
| Password | set via add-user.sh |

Works with Thunderbird, Apple Mail, Outlook, K-9 Mail, etc.

---

## Ports

| Port | Protocol | Purpose |
|------|----------|---------|
| 25   | TCP | SMTP — inbound from internet |
| 465  | TCP | SMTPS — outbound (implicit TLS) |
| 587  | TCP | Submission — outbound (STARTTLS) |
| 143  | TCP | IMAP |
| 993  | TCP | IMAPS |
| 995  | TCP | POP3S |
| 80   | TCP | HTTP (redirects to HTTPS) |
| 443  | TCP | HTTPS (webmail) |
