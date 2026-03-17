variable "project_id" {
  description = "GCloud project ID"
  type        = string
}

variable "region" {
  description = "GCloud region"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCloud zone"
  type        = string
  default     = "us-central1-a"
}

variable "machine_type" {
  description = "GCE machine type (e2-small is enough for a personal mail server)"
  type        = string
  default     = "e2-small"
}

variable "disk_size_gb" {
  description = "Boot disk size in GB (stores OS + Docker images + mail data)"
  type        = number
  default     = 50
}

variable "mail_hostname" {
  description = "Fully-qualified hostname, e.g. mail.example.com"
  type        = string
}

variable "admin_ssh_key" {
  description = "SSH public key for the admin user (paste contents of ~/.ssh/id_ed25519.pub)"
  type        = string
}

variable "admin_user" {
  description = "Linux username for SSH access"
  type        = string
  default     = "mailop"
}
