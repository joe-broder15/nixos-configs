# Temporary backport of nixpkgs#596428 (commit 7bdf9f8, merged 2026-12-02).
#
# Discord 1.0.170+ dropped the legacy module updater: it only loads the
# modules nixpkgs stages in the store when resources/build_info.json sets
# disableUpdater and localModulesRoot. The pinned nixpkgs (nixos-unstable,
# c555305 of 2026-12-01) does not set them, so Discord dies at launch with
# "Cannot find module 'discord_desktop_core'" (nixpkgs#587050, #597546).
#
# Upstream fixes this in the unwrapped package's postInstall; this
# reproduces it through the discord package's unwrappedDiscord argument,
# adding jq (build-time only) and the same build_info.json patch. The old
# wrapper's stageModules/disableBreakingUpdates --run hooks stay in place
# and are inert: 1.0.171 reads neither the ~/.config modules symlink nor
# the legacy settings.json keys they write.
#
# Remove this file, the import in zircon.nix, and restore plain `discord`
# in zircon.nix's home.packages once the nixpkgs input contains 7bdf9f8.
# Note `nix flake update` will not pick it up until the nixos-unstable
# branch is rebuilt; it was still at c555305 on 2026-12-05.
{ pkgs, ... }:

{
  home.packages = [
    (pkgs.discord.override {
      unwrappedDiscord =
        pkgs.discord.passthru.unwrappedDiscord.overrideAttrs (old: {
          nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.jq ];
          postInstall =
            (old.postInstall or "")
            + ''
              for app in $out/opt/*/; do
                jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                  "$app/resources/build_info.json" > build_info.json
                install -m444 build_info.json "$app/resources/build_info.json"
              done
            '';
        });
    })
  ];
}