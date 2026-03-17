# Rspamd web UI — bind only to localhost (Nginx proxies it)
bind_socket = "localhost:11334";

# Password is set via RSPAMD_PASSWORD env var in setup.sh
# Generate with: docker exec rspamd rspamadm pw
# Then paste the hash here:
# password = "$2$<hash>";
