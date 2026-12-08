# Shared Tailscale client. One reusable, preauthorized auth key (sops key
# tailscale/auth_key) lets every host join the tailnet by itself on boot:
# the pinned nixpkgs' tailscaled-autoconnect unit sends the key only while
# the node state is NeedsLogin/NeedsMachineAuth/Stopped, then waits for
# Running. Node state lives in /var/lib/tailscale/tailscaled.state and
# survives rebuilds, so the key is only used on the first join (or after
# the state is lost, where it re-authenticates without any manual step).
#
# Generate the key in the Tailscale admin console (Settings -> Keys) with
# Reusable and Preauthorized checked, and add it to secrets/common.yaml
# with sops before the first switch. MagicDNS (admin console default on)
# gives the hosts their tailnet names.
{
  config,
  ...
}:

{
  sops.secrets."tailscale/auth_key" = { };

  services.tailscale = {
    enable = true;
    authKeyFile = config.sops.secrets."tailscale/auth_key".path;
  };
}
