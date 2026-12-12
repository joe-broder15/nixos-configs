{
  config,
  lib,
  pkgs,
  ports,
  ...
}:

{
  environment.systemPackages = [ pkgs.resilio-sync ];

  sops.secrets."resilio_secrets/btskey" = {
    owner = "rslsync";
    path = "/run/secrets/resilio_secrets/license.btskey";
  };
  sops.secrets."resilio_secrets/shared_folder_keepass_rw_key" = {
    owner = "rslsync";
  };
  sops.secrets."resilio_secrets/ui_username" = {
    owner = "rslsync";
  };
  sops.secrets."resilio_secrets/ui_password" = {
    owner = "rslsync";
  };

  services.resilio = {
    enable = true;
    enableWebUI = true;
    httpListenAddr = "127.0.0.1";
    httpListenPort = lib.mkDefault ports.resilio.listen;
    directoryRoot = "/resilio-shared-folders";
  };

  systemd.services.resilio.serviceConfig.ExecStartPre =
    let
      btskeyPath = config.sops.secrets."resilio_secrets/btskey".path;
      keepassRwKeyPath = config.sops.secrets."resilio_secrets/shared_folder_keepass_rw_key".path;
    in
    lib.mkAfter [
      (pkgs.writeShellScript "resilio-inject-webui-creds" ''
        ${lib.getExe pkgs.jq} \
          --arg login "$(cat ${config.sops.secrets."resilio_secrets/ui_username".path})" \
          --arg password "$(cat ${config.sops.secrets."resilio_secrets/ui_password".path})" \
          '.webui.login = $login | .webui.password = $password' \
          /run/rslsync/config.json >/run/rslsync/config.json.new
        mv /run/rslsync/config.json.new /run/rslsync/config.json
      '')
      "${pkgs.coreutils}/bin/install -C -m 0640 -o rslsync -g rslsync ${btskeyPath} /resilio-shared-folders/license.btskey"
      "${pkgs.coreutils}/bin/install -C -m 0640 -o rslsync -g rslsync ${keepassRwKeyPath} /resilio-shared-folders/keepass_rw_key"
      "${lib.getExe pkgs.resilio-sync} --license ${btskeyPath} --config /run/rslsync/config.json"
    ];

  systemd.tmpfiles.rules = [
    "d /resilio-shared-folders 2775 rslsync rslsync - -"
  ];

  users.groups.rslsync.members = lib.attrNames (
    lib.filterAttrs (_: u: u.isNormalUser) config.users.users
  );
}
