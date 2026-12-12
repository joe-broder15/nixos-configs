{ user }:
{ config, ... }:

{
  sops.secrets."github_secrets/gh_token" = { };

  sops.templates."gh-hosts.yml" = {
    owner = config.users.users.${user}.name;
    mode = "0400";
    path = "${config.users.users.${user}.home}/.config/gh/hosts.yml";
    content = ''
      github.com:
          git_protocol: https
          oauth_token: ${config.sops.placeholder."github_secrets/gh_token"}
          user: joe-broder15
          users:
              joe-broder15:
                  oauth_token: ${config.sops.placeholder."github_secrets/gh_token"}
    '';
  };

  system.activationScripts.ghConfigDir = {
    deps = [ "users" ];
    text = ''
      install -d -m 0700 -o ${config.users.users.${user}.name} -g ${config.users.users.${user}.group} ${
        config.users.users.${user}.home
      }/.config/gh
    '';
  };
  system.activationScripts.setupSecrets.deps = [ "ghConfigDir" ];
}
