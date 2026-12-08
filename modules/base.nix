{
  config,
  lib,
  pkgs,
  ...
} @ args:
let
  # Tailscale's IPv4 (CGNAT) and IPv6 ranges: the YubiKey FIDO keys (Ed25519,
  # flagged by the Dec 2026 NSA guidance) only work from inside the tailnet.
  tailscaleOnly = ''from="100.64.0.0/10,fd7a:115c:a1e0::/48"'';
  sshKeys = [
    "${tailscaleOnly} sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIAKWfF9y67GxL3jIFcQfWvTOBOyIPtreimhYpxTHJ3CcAAAABHNzaDo= a@susbook.local"
    "${tailscaleOnly} sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAINlmapiWuvpREQGuJJBP/Pv2N3Tt9zIhXIkcAlFt0ZsnAAAABHNzaDo= a@susbook.local"
    # Hybrid post-quantum key (ML-DSA-44 + Ed25519, OpenSSH 10.6+). File key on
    # Alex's Mac, passphrase in 1Password. The two sk-ed25519 keys above stay until
    # this key and the YubiKey PIV RSA key are confirmed working on every host.
    "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVABXpg/TzxygjcQGkWXsWDujpRbNmUmY3Gv9PGullInQIIfIc63aTENWFssdhg5sl/aPjcu7eLb9kyQm5BwNLCmNAcuKPwY5s7cBpn9ixb9yjBLw/IiR8CQ661mvBeW4KT97Q0a5Wm2Qd0HbQjzpx7+90wpg5wdoflnZ9obBXp5IIoOJteee++nu583AZTHYq/+5AfFQWNkWBU22K2yrNdzshjXmTWBpWqaH6KPO2uX0CM8KHQ7Ek/G2niS/TpFYjJfwd367q14se31hv3qQdUXyjYEYNnJ0jyAFgGHwROqvX3AiiOehth01N7wV+AkfRdEKSSN43HthvYGX/rwEuUDTg+ueYM8F6RLdXg1n+KbImuyyz3nU61nCf6l2AU1kF4PegjC2sml7AZrVfcCktQXpWnE182o3RvPri3ycX5EYgrT2cGV8cO0/MhwNPDWPkE4Z4YsNVMg10oHrf3I2LA04ri7vfZqF29wiPUIiYvl1ZlaQdRij1yg2IsYfbgv86zehJ5BRQG7oxi4lEBfChnIz2YLxtV22ZJ+1ZD7fU73145K7fRGywc+2h43NjW09ah4yKaps0FfA1F57kQ9U9EJgBJ3+v5enPzV3sXUNP9WBsrCsMrORiBhsEMtEX8XakJx+Ja8Q5Dp3OwQpJJC79rShuDGMpBtfnXURnFy2rzWqCUev1AiasgEw73eokr8i7FnpK4uDQUIbfXhbXy525yLTwHbyhV+5H/sxhK5EOa+XqfAywnDgfrrhIb9nYz4FJRymTO6isozfta222A3FcWWXpnTTP2xh1g9M8lUD3kINHW6VIB/vpfRF43jswqVQdDTx+xLblCez+8XVOcDrVnfjpUHnKCaXN/znDUcqZazLLnV5Qgj/XWd4rApWT1c8GcAsyYlvwkU5WPo2MmiL13/OnmJfHu3/MITWBfW/afBCwb9jBcxZ5bQefqAiPqXstuE54OQ4MpnjN7e3LWKVZLp4mLyNoNP8LHGgGclhhFxtlnBcOzUNRvc2njcok5t57Ht4/Ukb5UoYMRbTRAHg3Co6etYUNf9fkaxPToYM0JsFXi9hUntX6E5Y+NBZ7EPGAxGmaj2R2PdDg4B+zcSx7Giv21GS6t+ijZYQWwodxTz24K+CI7vfJq/itB6GJTEINiWk5gy9sQKGfeZnKAuEAtX0pmV+pQFRtnCjctU/qXrMjYmQUPK4NVKka9nUMJpQ0fh6T0AU944BDuDAg+ZYh4k3UKxxM5iMcNCgSN+pJKP5B7GtChWHIsfgxZ+3kp/+jl2P7I7f6imNOdfNwJ1zLKketa5KH8677pH5i70xnhwYuz3hztxTBXtikvtf8lFqW8u/kN9uua92IqJVaT/S2EHvXQ4G9K8ponH0VlrfubmnLUDr/8vAS3EzuR57wMycH+X2TybeyR74JI+Tk5vD1smsiYt/tseaYxznCKPqCOZg4KR44YhVpsc/oVybHdlOAd2Zj56M/OhNo1jWF2bvR5Vs3UzCaWVpFZk3z4GK4IbkZ3rurzMvdy7pzVhfcVuxr/sZsB2Ty5skd9XOD5qTulyDdQroJz0eWpvxaIhoKJ8/Xt/ac/uZNzCyPIkyBd573Ug1+3gJoy4a4z+ruyeD2ygTWGZpj9y+kFm8nR/PYuL1AzH6doA/MlBmiSYHdYZouxgWsH0PTzPThT4tCdyWwrHeYT/+H3FRB1HlDU1gJ+JepuFPhLDcdosj/QAO62MtrsZqaX1SX6pzb376ZYfdPyYkZnp5MGtxJVNctm7JXiWqAdvnZzdHFZKU4K1B/bMkvk mldsa@parkalex.dev"
  ] ++ (args.extraPublicKeys or []); # this is used for unit-testing this module and can be removed if not needed
in
{
  # Users and passwords come only from this config; SSH keys are the only way in
  users.mutableUsers = false;

    # Console-only fallback (sshd rejects passwords); plaintext is in 1Password as "imposter4 root" (shared by all hosts)
  users.users.root = {
    hashedPassword = "$y$j9T$XIWnwSqIsWgVpPckLU8H71$pI79G2WvI9egP73VAcHWoUq8dCReNNPLYsWHEbIfkUD";
    openssh.authorizedKeys.keys = sshKeys;
  };

  users.users.alex = {
    isNormalUser = true;
    hashedPassword = "!";
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = sshKeys;
    shell = pkgs.fish;
  };

  # Sets up fish system-wide (completions, NixOS env) so it works as a login shell
  programs.fish.enable = true;

  # alex has no password; login is SSH-only with hardware-backed keys
  security.sudo = {
    wheelNeedsPassword = false;
    execWheelOnly = true;
  };

  security.pki.caCertificateBlacklist = [
    "Comodo AAA Services root"
  ]
  # emSign ECC Root CA - G3 was removed upstream by nss-cacert 3.131.1, and
  # blocklisting a cert that isn't in the store fails the cacert build.
  ++ lib.optional (lib.versionOlder pkgs.cacert.version "3.131.1") "emSign ECC Root CA - G3";

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.settings.auto-optimise-store = true;

  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 7d";
  };

  environment.systemPackages = map lib.lowPrio [
    pkgs.curl
    pkgs.gitMinimal
  ] ++ [
    # `rebuild`: switch to the latest config on GitHub now, instead of waiting for autoUpgrade
    (pkgs.writeShellScriptBin "rebuild" ''
      exec sudo nixos-rebuild switch --refresh \
        --flake github:alx-alexpark/server-cfg#${config.networking.hostName} "$@"
    '')
  ];
}
