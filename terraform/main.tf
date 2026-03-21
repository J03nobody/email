terraform {
  required_version = ">= 1.4"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 4.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# ─── Static external IP ──────────────────────────────────────────
resource "google_compute_address" "mail" {
  name   = "mail-server-ip"
  region = var.region
}

# ─── Firewall rules ──────────────────────────────────────────────
resource "google_compute_firewall" "mail_ingress" {
  name    = "mail-server-ingress"
  network = "default"

  # SSH (restrict to your IP in production)
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  # SMTP inbound (from internet)
  allow {
    protocol = "tcp"
    ports    = ["25"]
  }

  # Submission (authenticated clients)
  allow {
    protocol = "tcp"
    ports    = ["587", "465"]
  }

  # IMAP
  allow {
    protocol = "tcp"
    ports    = ["143", "993"]
  }

  # POP3
  allow {
    protocol = "tcp"
    ports    = ["110", "995"]
  }

  # HTTP / HTTPS (webmail + certbot)
  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["mail-server"]
}

# ─── Startup script ──────────────────────────────────────────────
locals {
  startup_script = <<-EOT
    #!/bin/bash
    set -e
    export DEBIAN_FRONTEND=noninteractive

    # Install Docker
    apt-get update
    apt-get install -y ca-certificates curl gnupg
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/debian/gpg | \
        gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
        https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
        > /etc/apt/sources.list.d/docker.list
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin git certbot

    # Add admin user to docker group
    usermod -aG docker ${var.admin_user}

    echo "Startup script complete. Clone the email repo and run setup.sh"
  EOT
}

# ─── Compute instance ─────────────────────────────────────────────
resource "google_compute_instance" "mail" {
  name         = "mail-server"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["mail-server"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = var.disk_size_gb
      type  = "pd-ssd"
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.mail.address
    }
  }

  metadata = {
    ssh-keys       = "${var.admin_user}:${var.admin_ssh_key}"
    startup-script = local.startup_script
    # Prevent GCloud from sending email alerts about this instance
    # sending outbound SMTP
    block-project-ssh-keys = "false"
  }

  # Allow sending email on port 25 (requires GCloud support ticket
  # to unblock port 25 on new projects — see README)
  # service_account not required for a standalone mail server

  labels = {
    role = "mail-server"
  }
}

# ─── DNS (optional — uses GCloud DNS) ────────────────────────────
# Uncomment if your domain is managed in GCloud DNS
#
# resource "google_dns_managed_zone" "mail_zone" {
#   name     = "mail-zone"
#   dns_name = "${split(".", var.mail_hostname)[1]}.${split(".", var.mail_hostname)[2]}."
# }
#
# resource "google_dns_record_set" "mx" {
#   name         = "${split(".", var.mail_hostname)[1]}.${split(".", var.mail_hostname)[2]}."
#   type         = "MX"
#   ttl          = 300
#   managed_zone = google_dns_managed_zone.mail_zone.name
#   rrdatas      = ["10 ${var.mail_hostname}."]
# }
#
# resource "google_dns_record_set" "a" {
#   name         = "${var.mail_hostname}."
#   type         = "A"
#   ttl          = 300
#   managed_zone = google_dns_managed_zone.mail_zone.name
#   rrdatas      = [google_compute_address.mail.address]
# }
