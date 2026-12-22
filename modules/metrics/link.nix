# Shared by both ends of the metrics push: the metrics VM (./collector.nix) sends to
# external0 (services/monitoring), so external0 never connects to the home network.
#
# The metrics VM makes its own key on first boot, and only the certificate goes here.
# After reinstalling it, replace ./push-cert.pem with the new one. There, as root:
#   cat /var/lib/metrics-push/cert.pem
# While pushCert is null, external0 takes no metrics from it.
{
  domain = "metrics.parkalex.dev";
  # external0, straight over the home network instead of through relay0
  address = "10.67.20.100";
  pushCert = ./push-cert.pem;
}
