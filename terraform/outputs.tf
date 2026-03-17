output "server_ip" {
  description = "Static IP address of the mail server"
  value       = google_compute_address.mail.address
}

output "ssh_command" {
  description = "SSH into the server"
  value       = "ssh ${var.admin_user}@${google_compute_address.mail.address}"
}

output "dns_records" {
  description = "DNS records to create at your registrar"
  value = <<-EOT
    # ── Required DNS records ──────────────────────────────────────
    #  Add these at your domain registrar (Cloudflare, Route53, etc.)

    A     ${var.mail_hostname}                 ${google_compute_address.mail.address}
    MX    <your-domain>                        ${var.mail_hostname}  (priority 10)
    TXT   <your-domain>                        "v=spf1 mx ~all"
    TXT   mail._domainkey.<your-domain>        <run gen-dkim.sh to get this value>
    TXT   _dmarc.<your-domain>                 "v=DMARC1; p=quarantine; rua=mailto:admin@<your-domain>"

    # PTR record (reverse DNS) — set in GCloud console under
    # External IP Addresses → Edit → Custom PTR
    PTR   ${google_compute_address.mail.address}  ${var.mail_hostname}
  EOT
}
