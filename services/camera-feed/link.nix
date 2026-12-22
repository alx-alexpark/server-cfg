# Shared by both ends of the live picture on the dashboard: internal0 (./push.nix)
# sends it to external0 (./default.nix), so external0 never connects to the home
# network. The same idea as modules/metrics/link.nix.
#
# internal0 makes its own key on first boot, and only the certificate goes here.
# After reinstalling it, replace ./push-cert.pem with the new one. There, as root:
#   cat /var/lib/camera-push/cert.pem
# Without that file, external0 takes no pictures.
{
  # Points at relay0, like the other sites, for its certificate
  domain = "camera.parkalex.dev";
  # external0, straight over the home network instead of through relay0
  address = "10.67.20.100";
  pushCert = if builtins.pathExists ./push-cert.pem then ./push-cert.pem else null;
}
