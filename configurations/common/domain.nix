# Shared base domain for the reverse proxy (common/proxy.nix), the dashboard
# (common/homer.nix), the port table (common/ports.nix), and the Cyclops model
# vhosts (common/ai-stack.nix).
{ ... }:
{
  # "local." subdomain keeps this apart from the public "ddns." domain used by
  # common/namecheap-ddns-updater.nix, avoiding wildcard-cert/DNS conflicts.
  _module.args.baseDomain = "local.clubtropicalexcellent.vip";
}
