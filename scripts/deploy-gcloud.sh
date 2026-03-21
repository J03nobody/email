#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  deploy-gcloud.sh — Deploy the email stack to Google Cloud
#  Usage: bash scripts/deploy-gcloud.sh
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

# ── Colors ────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}[deploy]${RESET} $*"; }
success() { echo -e "${GREEN}[✓]${RESET} $*"; }
warn()    { echo -e "${YELLOW}[!]${RESET} $*"; }
die()     { echo -e "${RED}[✗] $*${RESET}" >&2; exit 1; }
header()  { echo -e "\n${BOLD}━━━ $* ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"; }

# ── 1. Check prerequisites ────────────────────────────────────────
header "Checking prerequisites"

check_cmd() {
    if command -v "$1" &>/dev/null; then
        success "$1 found ($(command -v "$1"))"
    else
        die "$1 not found. Install it first:\n  $2"
    fi
}

check_cmd gcloud   "https://cloud.google.com/sdk/docs/install"
check_cmd terraform "https://developer.hashicorp.com/terraform/install"
check_cmd ssh-keygen "Install openssh-client"
check_cmd openssl  "Install openssl"

# ── 2. Load / create .env ─────────────────────────────────────────
header "Configuration"

cd "$ROOT_DIR"

if [[ ! -f .env ]]; then
    cp .env.example .env
    warn ".env created from template — please fill in values:"
fi

# Prompt for required values if not set
prompt_env() {
    local KEY="$1" PROMPT="$2" DEFAULT="${3:-}"
    local CURRENT
    CURRENT=$(grep "^${KEY}=" .env 2>/dev/null | cut -d= -f2- | tr -d '"' || true)

    if [[ -z "$CURRENT" || "$CURRENT" == *"changeme"* || "$CURRENT" == *"example.com"* ]]; then
        if [[ -n "$DEFAULT" ]]; then
            read -r -p "  $PROMPT [$DEFAULT]: " VAL
            VAL="${VAL:-$DEFAULT}"
        else
            read -r -p "  $PROMPT: " VAL
        fi
        # Update or append in .env
        if grep -q "^${KEY}=" .env; then
            sed -i "s|^${KEY}=.*|${KEY}=${VAL}|" .env
        else
            echo "${KEY}=${VAL}" >> .env
        fi
        echo "$VAL"
    else
        echo "$CURRENT"
    fi
}

echo ""
info "Enter your mail server details (press Enter to keep existing values):"
echo ""

MAIL_DOMAIN=$(prompt_env "MAIL_DOMAIN" "Mail domain (e.g. example.com)")
MAIL_HOSTNAME=$(prompt_env "MAIL_HOSTNAME" "Mail hostname" "mail.${MAIL_DOMAIN}")

set -a; source .env; set +a

# ── 3. GCloud project ─────────────────────────────────────────────
header "Google Cloud setup"

# Check auth
if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null | grep -q "@"; then
    info "Not logged in to GCloud. Opening browser login …"
    gcloud auth login
fi

ACTIVE_ACCOUNT=$(gcloud auth list --filter=status:ACTIVE --format="value(account)" | head -1)
success "Authenticated as: $ACTIVE_ACCOUNT"

# Pick or create project
echo ""
info "Available GCloud projects:"
gcloud projects list --format="table(projectId,name)" 2>/dev/null || true
echo ""
read -r -p "  Enter GCloud project ID (or press Enter to create new): " PROJECT_ID

if [[ -z "$PROJECT_ID" ]]; then
    read -r -p "  New project ID (letters/numbers/hyphens): " PROJECT_ID
    gcloud projects create "$PROJECT_ID" --name="$PROJECT_ID"
    success "Created project: $PROJECT_ID"
fi

gcloud config set project "$PROJECT_ID"

# Enable required APIs
info "Enabling required GCloud APIs …"
gcloud services enable compute.googleapis.com dns.googleapis.com storage.googleapis.com --quiet
success "APIs enabled"

# ── Create GCS bucket for Terraform state ─────────────────────────
TFSTATE_BUCKET="${PROJECT_ID}-tfstate"
if gsutil ls -b "gs://${TFSTATE_BUCKET}" &>/dev/null; then
    success "Terraform state bucket already exists: gs://${TFSTATE_BUCKET}"
else
    info "Creating Terraform state bucket: gs://${TFSTATE_BUCKET} …"
    gsutil mb -p "$PROJECT_ID" -l "$REGION" "gs://${TFSTATE_BUCKET}"
    gsutil versioning set on "gs://${TFSTATE_BUCKET}"
    success "Bucket created with versioning enabled"
fi

# Write backend.tf so Terraform uses the GCS bucket for state
cat > "$ROOT_DIR/terraform/backend.tf" <<EOF
terraform {
  backend "gcs" {
    bucket = "${TFSTATE_BUCKET}"
    prefix = "mail-server"
  }
}
EOF
success "backend.tf written"

# ── 4. SSH key ────────────────────────────────────────────────────
header "SSH key"

SSH_KEY_PATH="$ROOT_DIR/data/ssh/mail_server"
mkdir -p "$ROOT_DIR/data/ssh"

if [[ ! -f "${SSH_KEY_PATH}" ]]; then
    info "Generating dedicated SSH key pair for mail server …"
    ssh-keygen -t ed25519 -f "$SSH_KEY_PATH" -N "" -C "mail-server-deploy"
    chmod 600 "$SSH_KEY_PATH"
    success "SSH key generated: ${SSH_KEY_PATH}"
else
    success "SSH key already exists: ${SSH_KEY_PATH}"
fi

SSH_PUB_KEY=$(cat "${SSH_KEY_PATH}.pub")

# ── 5. Terraform tfvars ───────────────────────────────────────────
header "Terraform configuration"

TFVARS="$ROOT_DIR/terraform/terraform.tfvars"

if [[ ! -f "$TFVARS" ]]; then
    cp "$ROOT_DIR/terraform/terraform.tfvars.example" "$TFVARS"
fi

# Ask for region
echo ""
info "Common GCloud regions:"
echo "  us-central1 (Iowa)     | europe-west1 (Belgium)"
echo "  us-east1 (S. Carolina) | asia-east1 (Taiwan)"
echo ""
read -r -p "  Region [us-central1]: " REGION
REGION="${REGION:-us-central1}"
ZONE="${REGION}-a"

# Machine type
echo ""
info "Machine types:"
echo "  e2-micro  — ~\$7/mo  (1 vCPU, 1GB RAM) — minimum"
echo "  e2-small  — ~\$15/mo (2 vCPU, 2GB RAM) — recommended"
echo "  e2-medium — ~\$28/mo (2 vCPU, 4GB RAM) — comfortable"
echo ""
read -r -p "  Machine type [e2-small]: " MACHINE_TYPE
MACHINE_TYPE="${MACHINE_TYPE:-e2-small}"

# Admin username
read -r -p "  Admin SSH username [mailop]: " ADMIN_USER
ADMIN_USER="${ADMIN_USER:-mailop}"

# Write terraform.tfvars
cat > "$TFVARS" <<EOF
# Auto-generated by deploy-gcloud.sh
project_id    = "${PROJECT_ID}"
region        = "${REGION}"
zone          = "${ZONE}"
machine_type  = "${MACHINE_TYPE}"
disk_size_gb  = 50
mail_hostname = "${MAIL_HOSTNAME}"
mail_domain   = "${MAIL_DOMAIN}"
admin_user    = "${ADMIN_USER}"
admin_ssh_key = "${SSH_PUB_KEY}"

# DNS — set use_cloudflare=true and fill in tokens to automate DNS
use_cloudflare       = false
cloudflare_api_token = ""
cloudflare_zone_id   = ""
dkim_public_key      = ""
dns_zone_name        = ""
EOF

success "terraform.tfvars written"

# ── 6. Terraform apply ────────────────────────────────────────────
header "Provisioning VM"

cd "$ROOT_DIR/terraform"

terraform init -upgrade
echo ""
terraform plan -out=tfplan
echo ""
read -r -p "Apply this plan? [y/N] " CONFIRM
[[ "$CONFIRM" =~ ^[Yy]$ ]] || { warn "Aborted."; exit 0; }

terraform apply tfplan

SERVER_IP=$(terraform output -raw server_ip)
success "VM created! IP: ${SERVER_IP}"

cd "$ROOT_DIR"

# ── 7. Wait for VM to be ready ────────────────────────────────────
header "Waiting for VM to start"

info "Waiting for SSH to become available …"
for i in $(seq 1 30); do
    if ssh -i "$SSH_KEY_PATH" \
           -o StrictHostKeyChecking=no \
           -o ConnectTimeout=5 \
           -o BatchMode=yes \
           "${ADMIN_USER}@${SERVER_IP}" "echo ok" &>/dev/null; then
        success "SSH is up"
        break
    fi
    echo -n "."
    sleep 5
done
echo ""

# ── 8. Copy repo to server ────────────────────────────────────────
header "Uploading files to server"

REMOTE="${ADMIN_USER}@${SERVER_IP}"
SSH_OPTS="-i $SSH_KEY_PATH -o StrictHostKeyChecking=no"

# Create a clean archive of the project (exclude secrets already on server)
info "Creating project archive …"
tar -czf /tmp/email_deploy.tar.gz \
    -C "$ROOT_DIR" \
    --exclude='.git' \
    --exclude='backups' \
    --exclude='data/ssl' \
    --exclude='data/dkim' \
    --exclude='data/mail' \
    .

info "Uploading to server …"
scp $SSH_OPTS /tmp/email_deploy.tar.gz "${REMOTE}:/home/${ADMIN_USER}/"
rm /tmp/email_deploy.tar.gz

ssh $SSH_OPTS "$REMOTE" "
    mkdir -p /home/${ADMIN_USER}/email
    tar -xzf /home/${ADMIN_USER}/email_deploy.tar.gz -C /home/${ADMIN_USER}/email
    rm /home/${ADMIN_USER}/email_deploy.tar.gz
    # Add docker group (startup script may have just run)
    sudo usermod -aG docker ${ADMIN_USER} 2>/dev/null || true
"
success "Files uploaded"

# ── 9. Wait for Docker to be installed by startup script ──────────
header "Waiting for Docker to be ready"

info "Waiting for Docker installation to complete (startup script may still be running) …"
for i in $(seq 1 24); do
    if ssh $SSH_OPTS "$REMOTE" "docker --version" &>/dev/null; then
        success "Docker is ready"
        break
    fi
    echo -n "."
    sleep 10
done
echo ""

# ── 10. SSL certificates ──────────────────────────────────────────
header "SSL certificates"

echo ""
warn "Port 80 on ${SERVER_IP} must be reachable and DNS must point to it."
echo ""
echo "  DNS A record needed: ${MAIL_HOSTNAME} → ${SERVER_IP}"
echo ""
read -r -p "  Has the DNS A record been set and propagated? [y/N] " DNS_READY

if [[ "$DNS_READY" =~ ^[Yy]$ ]]; then
    info "Requesting Let's Encrypt certificate on server …"
    ssh $SSH_OPTS "$REMOTE" "
        sudo certbot certonly --standalone --non-interactive --agree-tos \
            -m admin@${MAIL_DOMAIN} \
            -d ${MAIL_HOSTNAME}
        sudo mkdir -p /home/${ADMIN_USER}/email/data/ssl
        sudo cp /etc/letsencrypt/live/${MAIL_HOSTNAME}/fullchain.pem /home/${ADMIN_USER}/email/data/ssl/
        sudo cp /etc/letsencrypt/live/${MAIL_HOSTNAME}/privkey.pem   /home/${ADMIN_USER}/email/data/ssl/
        sudo chown -R ${ADMIN_USER}:${ADMIN_USER} /home/${ADMIN_USER}/email/data/ssl/
    "
    success "SSL certificate installed"
else
    warn "Skipping SSL. You can run scripts/renew-ssl.sh on the server later."
    warn "Using self-signed cert for now …"
    ssh $SSH_OPTS "$REMOTE" "
        mkdir -p /home/${ADMIN_USER}/email/data/ssl
        openssl req -x509 -newkey rsa:4096 \
            -keyout /home/${ADMIN_USER}/email/data/ssl/privkey.pem \
            -out    /home/${ADMIN_USER}/email/data/ssl/fullchain.pem \
            -sha256 -days 90 -nodes \
            -subj '/CN=${MAIL_HOSTNAME}'
    "
    warn "Self-signed cert created. Mail clients will show a warning until you get a real cert."
fi

# ── 11. Generate DKIM on server ───────────────────────────────────
header "DKIM key generation"

info "Generating DKIM key on server …"
DKIM_OUTPUT=$(ssh $SSH_OPTS "$REMOTE" "
    cd /home/${ADMIN_USER}/email
    bash scripts/gen-dkim.sh ${MAIL_DOMAIN} mail
")
echo "$DKIM_OUTPUT"

# Extract DKIM public key for display
DKIM_VALUE=$(ssh $SSH_OPTS "$REMOTE" "
    openssl rsa -in /home/${ADMIN_USER}/email/data/dkim/${MAIL_DOMAIN}.mail.key \
        -pubout 2>/dev/null | grep -v '^-----' | tr -d '\n'
")

# ── 12. Start the stack ───────────────────────────────────────────
header "Starting email stack"

ssh $SSH_OPTS "$REMOTE" "
    cd /home/${ADMIN_USER}/email
    cp .env.example .env 2>/dev/null || true
    sed -i 's|^MAIL_DOMAIN=.*|MAIL_DOMAIN=${MAIL_DOMAIN}|' .env
    sed -i 's|^MAIL_HOSTNAME=.*|MAIL_HOSTNAME=${MAIL_HOSTNAME}|' .env
    newgrp docker <<DOCKERCMD
    docker compose build
    docker compose up -d
DOCKERCMD
"
success "Stack is running"

# ── 13. Summary ───────────────────────────────────────────────────
header "Done!"

echo ""
echo -e "${BOLD}Server IP:${RESET}   ${SERVER_IP}"
echo -e "${BOLD}Webmail:${RESET}     https://${MAIL_HOSTNAME}"
echo -e "${BOLD}SSH:${RESET}         ssh -i data/ssh/mail_server ${ADMIN_USER}@${SERVER_IP}"
echo ""
echo -e "${BOLD}━━━ DNS records to add ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""
echo "  A     ${MAIL_HOSTNAME}                 ${SERVER_IP}"
echo "  MX    ${MAIL_DOMAIN}                   ${MAIL_HOSTNAME}  (priority 10)"
echo "  TXT   ${MAIL_DOMAIN}                   \"v=spf1 mx ~all\""
echo "  TXT   mail._domainkey.${MAIL_DOMAIN}   \"v=DKIM1; k=rsa; p=${DKIM_VALUE}\""
echo "  TXT   _dmarc.${MAIL_DOMAIN}            \"v=DMARC1; p=quarantine; rua=mailto:admin@${MAIL_DOMAIN}\""
echo ""
echo -e "${YELLOW}PTR record:${RESET} Go to GCloud Console → VPC Network → External IP Addresses"
echo "            Edit the IP → set Custom PTR to: ${MAIL_HOSTNAME}"
echo ""
echo -e "${BOLD}━━━ Next steps ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""
echo "  1. Add DNS records above at your registrar"
echo "  2. Add your first email user:"
echo "       ssh -i data/ssh/mail_server ${ADMIN_USER}@${SERVER_IP}"
echo "       cd email && bash scripts/add-user.sh you@${MAIL_DOMAIN}"
echo ""
echo -e "${YELLOW}Port 25 note:${RESET} If you can't receive mail, file a GCloud quota request:"
echo "  console.cloud.google.com → IAM & Admin → Quotas → search 'smtp'"
echo ""
