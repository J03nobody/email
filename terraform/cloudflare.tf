# ─────────────────────────────────────────────────────────────────
#  cloudflare.tf — DNS via Cloudflare (most popular option)
#  Enable by setting: use_cloudflare = true in terraform.tfvars
# ─────────────────────────────────────────────────────────────────

variable "use_cloudflare" {
  description = "Set to true to manage DNS with Cloudflare"
  type        = bool
  default     = false
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token with DNS:Edit permission"
  type        = string
  default     = ""
  sensitive   = true
}

variable "cloudflare_zone_id" {
  description = "Cloudflare Zone ID (found in the Cloudflare dashboard Overview)"
  type        = string
  default     = ""
}

provider "cloudflare" {
  # When use_cloudflare=false all resources have count=0, so the provider
  # never makes API calls. The dummy token satisfies format validation.
  api_token = var.use_cloudflare ? var.cloudflare_api_token : "0000000000000000000000000000000000000000"
}

# ── A record: mail.example.com → server IP ────────────────────────
resource "cloudflare_record" "a_mail" {
  count   = var.use_cloudflare ? 1 : 0
  zone_id = var.cloudflare_zone_id
  name    = var.mail_hostname
  value   = google_compute_address.mail.address
  type    = "A"
  ttl     = 300
  # IMPORTANT: disable Cloudflare proxy for mail server
  # Proxied traffic breaks SMTP (port 25/587/465 are not proxied anyway)
  proxied = false
}

# ── MX record ────────────────────────────────────────────────────
resource "cloudflare_record" "mx" {
  count    = var.use_cloudflare ? 1 : 0
  zone_id  = var.cloudflare_zone_id
  name     = var.mail_domain
  value    = var.mail_hostname
  type     = "MX"
  priority = 10
  ttl      = 300
}

# ── SPF ───────────────────────────────────────────────────────────
resource "cloudflare_record" "spf" {
  count   = var.use_cloudflare ? 1 : 0
  zone_id = var.cloudflare_zone_id
  name    = var.mail_domain
  value   = "v=spf1 mx a:${var.mail_hostname} ~all"
  type    = "TXT"
  ttl     = 300
}

# ── DMARC ────────────────────────────────────────────────────────
resource "cloudflare_record" "dmarc" {
  count   = var.use_cloudflare ? 1 : 0
  zone_id = var.cloudflare_zone_id
  name    = "_dmarc.${var.mail_domain}"
  value   = "v=DMARC1; p=quarantine; sp=quarantine; rua=mailto:admin@${var.mail_domain}; adkim=r; aspf=r"
  type    = "TXT"
  ttl     = 300
}

# ── DKIM ────────────────────────────────────────────────────────
resource "cloudflare_record" "dkim" {
  count   = var.use_cloudflare && var.dkim_public_key != "" ? 1 : 0
  zone_id = var.cloudflare_zone_id
  name    = "mail._domainkey.${var.mail_domain}"
  value   = "v=DKIM1; k=rsa; p=${var.dkim_public_key}"
  type    = "TXT"
  ttl     = 300
}

# ── DMARC reporting inbox (optional) ────────────────────────────
# Cloudflare Email Routing can forward dmarc-reports@ to your inbox
# if you don't want to process XML reports yourself.
