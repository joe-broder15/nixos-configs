{
  config,
  lib,
  pkgs,
  ...
}:
let
  bridgeUser = "protonmail-bridge";
  bridgeGroup = "protonmail-bridge";
  bridgeHome = "/var/lib/protonmail-bridge";
  bridgeGnupg = "${bridgeHome}/.gnupg";
  bridgePass = "${bridgeHome}/.password-store";
  tlsDir = "${bridgeHome}/tls";
  tlsCert = "${tlsDir}/cert.pem";
  tlsKey = "${tlsDir}/key.pem";
  imapPort = 1143;
  smtpPort = 1025;
  hermesGateway = "172.30.13.1";
  hermesHome = "/var/lib/hermes/home";
  hermesContainerHome = "/home/hermes";
  himalayaDir = "${hermesHome}/.config/himalaya";
  himalayaConfig = "${himalayaDir}/config.toml";
  himalayaPassword = "${himalayaDir}/imap-password";
  himalayaCert = "${himalayaDir}/bridge-cert.pem";
  himalayaContainerConfig = "${hermesContainerHome}/.config/himalaya/config.toml";
  himalayaContainerPassword = "${hermesContainerHome}/.config/himalaya/imap-password";
  himalayaContainerCert = "${hermesContainerHome}/.config/himalaya/bridge-cert.pem";
  bridgePath = lib.makeBinPath [
    pkgs.protonmail-bridge
    pkgs.pass
    pkgs.gnupg
    pkgs.libsecret
    pkgs.pinentry-curses
    pkgs.coreutils
    pkgs.gnugrep
  ];
  bridgeEnv = ''
    export HOME=${bridgeHome}
    export USER=${bridgeUser}
    export LOGNAME=${bridgeUser}
    export GNUPGHOME=${bridgeGnupg}
    export PASSWORD_STORE_DIR=${bridgePass}
    export PATH=${bridgePath}
  '';
  ensureTls = pkgs.writeShellScript "protonmail-bridge-ensure-tls" ''
    set -eu
    ${bridgeEnv}
    install -d -m 0700 -o ${bridgeUser} -g ${bridgeGroup} ${bridgeHome} ${bridgeGnupg} ${tlsDir}
    if [ ! -f ${tlsCert} ] || [ ! -f ${tlsKey} ]; then
      ${pkgs.openssl}/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
        -keyout ${tlsKey} -out ${tlsCert} \
        -subj "/CN=127.0.0.1" \
        -addext "subjectAltName=IP:127.0.0.1,IP:${hermesGateway},DNS:localhost" \
        -addext "basicConstraints=critical,CA:TRUE"
      chown ${bridgeUser}:${bridgeGroup} ${tlsCert} ${tlsKey}
      chmod 0644 ${tlsCert}
      chmod 0600 ${tlsKey}
    fi
    if getent passwd hermes >/dev/null; then
      install -d -m 0700 -o hermes -g hermes ${himalayaDir}
      install -m 0644 -o hermes -g hermes ${tlsCert} ${himalayaCert}
    fi
  '';
  initKeyring = pkgs.writeShellScript "protonmail-bridge-init-keyring" ''
        set -eu
        ${bridgeEnv}
        install -d -m 0700 ${bridgeHome} ${bridgeGnupg} ${bridgePass}
        if ! ${pkgs.gnupg}/bin/gpg --list-secret-keys --with-colons | ${pkgs.gnugrep}/bin/grep -q '^fpr:'; then
          ${pkgs.gnupg}/bin/gpg --batch --generate-key <<'EOF'
    %no-protection
    Key-Type: RSA
    Key-Length: 3072
    Name-Real: ProtonMail Bridge
    Name-Email: protonmail-bridge@localhost
    Expire-Date: 0
    %commit
    EOF
        fi
        if [ ! -f ${bridgePass}/.gpg-id ]; then
          fpr="$(${pkgs.gnupg}/bin/gpg --list-secret-keys --with-colons | ${pkgs.gnugrep}/bin/grep '^fpr:' | ${pkgs.coreutils}/bin/head -n1 | ${pkgs.coreutils}/bin/cut -d: -f10)"
          ${pkgs.pass}/bin/pass init "$fpr"
        fi
        ${pkgs.gnupg}/bin/gpgconf --launch gpg-agent
  '';
  importCert = pkgs.writeShellScript "protonmail-bridge-import-cert" ''
    set -eu
    ${bridgeEnv}
    printf 'cert import\n%s\n%s\nexit\n' ${tlsCert} ${tlsKey} | ${pkgs.protonmail-bridge}/bin/protonmail-bridge --cli
  '';
  loginHelper = pkgs.writeShellScriptBin "protonmail-bridge-login" ''
    set -eu
    if [ "$(${pkgs.coreutils}/bin/id -u)" -ne 0 ]; then
      printf '%s\n' "run as root: sudo protonmail-bridge-login" >&2
      exit 1
    fi
    ${pkgs.systemd}/bin/systemctl stop protonmail-bridge.service || true
    ${ensureTls}
    ${pkgs.util-linux}/bin/runuser -u ${bridgeUser} -- ${initKeyring}
    printf '%s\n' "Starting protonmail-bridge --cli as ${bridgeUser}."
    printf '%s\n' "Run login, then info, then exit. Copy the Bridge password from info; it is not the Proton account password."
    ${pkgs.util-linux}/bin/runuser -u ${bridgeUser} -- ${pkgs.coreutils}/bin/env \
      HOME=${bridgeHome} \
      USER=${bridgeUser} \
      LOGNAME=${bridgeUser} \
      GNUPGHOME=${bridgeGnupg} \
      PASSWORD_STORE_DIR=${bridgePass} \
      PATH=${bridgePath} \
      ${pkgs.protonmail-bridge}/bin/protonmail-bridge --cli
    ${pkgs.util-linux}/bin/runuser -u ${bridgeUser} -- ${importCert} || true
    ${pkgs.systemd}/bin/systemctl start protonmail-bridge.service
    if getent passwd hermes >/dev/null; then
      install -d -m 0700 -o hermes -g hermes ${himalayaDir}
      install -m 0644 -o hermes -g hermes ${tlsCert} ${himalayaCert}
    fi
    printf '%s\n' "Bridge service restarted. Put the info password in sops key protonmail/bridge_imap_password and the account email in protonmail/bridge_email, then rebuild."
  '';
  bridgeStart = pkgs.writeShellScript "protonmail-bridge-start" ''
    set -eu
    ${bridgeEnv}
    ${pkgs.gnupg}/bin/gpgconf --launch gpg-agent
    exec ${pkgs.protonmail-bridge}/bin/protonmail-bridge --noninteractive --log-level info
  '';
  protonMail = pkgs.writeShellScriptBin "proton-mail" ''
    set -eu
    config=${himalayaContainerConfig}
    himalaya=${pkgs.himalaya}/bin/himalaya
    args=()
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --json|--help|-h|--version|-V)
          args+=("$1")
          shift
          ;;
        --log-level|--log)
          if [ "$#" -lt 2 ]; then
            printf '%s\n' "proton-mail: $1 needs a value" >&2
            exit 1
          fi
          args+=("$1" "$2")
          shift 2
          ;;
        --)
          shift
          break
          ;;
        -*)
          printf '%s\n' "proton-mail: refusing option $1" >&2
          exit 1
          ;;
        *)
          break
          ;;
      esac
    done
    if [ "$#" -eq 0 ]; then
      exec "$himalaya" --help
    fi
    if [ ! -f "$config" ]; then
      printf '%s\n' "proton-mail: missing $config" >&2
      exit 1
    fi
    cmd="''${1-}"
    sub="''${2-}"
    allow=0
    case "$cmd" in
      ""|help|--help|-h|--version|-V)
        allow=1
        ;;
      mailbox)
        case "$sub" in
          list|ls|help|--help|-h) allow=1 ;;
        esac
        ;;
      envelope)
        case "$sub" in
          list|ls|search|sr|help|--help|-h) allow=1 ;;
        esac
        ;;
      message|msg)
        case "$sub" in
          read|help|--help|-h) allow=1 ;;
        esac
        ;;
      attachment)
        case "$sub" in
          list|ls|help|--help|-h) allow=1 ;;
        esac
        ;;
      imap)
        case "$sub" in
          list|status|search|sort|thread|fetch|flag|id|help|--help|-h) allow=1 ;;
        esac
        ;;
      account)
        case "$sub" in
          list|ls|help|--help|-h) allow=1 ;;
        esac
        ;;
    esac
    if [ "$allow" -ne 1 ]; then
      printf '%s\n' "proton-mail: read-only; allowed commands are mailbox list, envelope list, envelope search, message read, attachment list, and imap fetch/search/list/status" >&2
      exit 1
    fi
    for arg in "$@"; do
      case "$arg" in
        --seen)
          printf '%s\n' "proton-mail: refusing --seen so message flags stay unchanged" >&2
          exit 1
          ;;
      esac
    done
    exec "$himalaya" -c "$config" -a proton -b imap "''${args[@]}" "$@"
  '';
  protonMailSkill = ''
    ---
    name: proton-mail
    description: Read-only Proton Mail on cyclops through the local Bridge IMAP proxy. Use proton-mail to list folders, search, and read messages. Never send, delete, move, or change flags.
    ---

    Proton Mail is available only through the read-only `${protonMail}/bin/proton-mail` command. It talks IMAP to Proton Mail Bridge at 172.30.13.1:1143 with STARTTLS. SMTP is not available.

    Load this skill before any mail work. Use `${protonMail}/bin/proton-mail`, never `himalaya`, and never pass `--seen`.

    List folders:

    ```
    ${protonMail}/bin/proton-mail mailbox list
    ```

    List recent inbox envelopes:

    ```
    ${protonMail}/bin/proton-mail envelope list
    ${protonMail}/bin/proton-mail envelope list -m INBOX -s 20
    ```

    Search:

    ```
    ${protonMail}/bin/proton-mail envelope search from alice@example.com
    ${protonMail}/bin/proton-mail envelope search subject invoice and after 2026-01-01
    ${protonMail}/bin/proton-mail envelope search body meeting -m INBOX
    ```

    Read a message without marking it seen:

    ```
    ${protonMail}/bin/proton-mail message read ID
    ${protonMail}/bin/proton-mail message read ID -m INBOX
    ${protonMail}/bin/proton-mail --json message read ID
    ```

    List attachments:

    ```
    ${protonMail}/bin/proton-mail attachment list ID
    ```

    JSON output is available with `--json` before the subcommand.

    Do not send, reply, forward, delete, move, copy, flag, or otherwise mutate mail. Those commands are blocked.
  '';
in
{
  users.groups.${bridgeGroup} = { };
  users.users.${bridgeUser} = {
    isSystemUser = true;
    group = bridgeGroup;
    home = bridgeHome;
    createHome = true;
    homeMode = "0700";
  };

  environment.systemPackages = [
    pkgs.protonmail-bridge
    pkgs.pass
    pkgs.gnupg
    loginHelper
    protonMail
  ];

  sops.secrets."protonmail/bridge_email" = { };
  sops.secrets."protonmail/bridge_imap_password" = { };

  sops.templates."hermes-himalaya-imap-password" = {
    owner = "hermes";
    group = "hermes";
    mode = "0600";
    path = himalayaPassword;
    content = ''
      ${config.sops.placeholder."protonmail/bridge_imap_password"}
    '';
  };

  sops.templates."hermes-himalaya-config.toml" = {
    owner = "hermes";
    group = "hermes";
    mode = "0600";
    path = himalayaConfig;
    content = ''
      [accounts.proton]
      default = true
      email = "${config.sops.placeholder."protonmail/bridge_email"}"
      imap.server = "imap://${hermesGateway}:${toString imapPort}"
      imap.starttls = true
      imap.tls.cert = "${himalayaContainerCert}"
      imap.sasl.plain.username = "${config.sops.placeholder."protonmail/bridge_email"}"
      imap.sasl.plain.password.command = "cat ${himalayaContainerPassword}"
    '';
  };

  systemd.services.protonmail-bridge = {
    description = "Proton Mail Bridge";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [
      pkgs.protonmail-bridge
      pkgs.pass
      pkgs.gnupg
      pkgs.libsecret
      pkgs.pinentry-curses
    ];
    serviceConfig = {
      User = bridgeUser;
      Group = bridgeGroup;
      StateDirectory = "protonmail-bridge";
      WorkingDirectory = bridgeHome;
      ExecStartPre = [
        "+${ensureTls}"
        initKeyring
      ];
      ExecStart = bridgeStart;
      Restart = "on-failure";
      RestartSec = 5;
      NoNewPrivileges = true;
      PrivateTmp = true;
    };
    environment = {
      HOME = bridgeHome;
      GNUPGHOME = bridgeGnupg;
      PASSWORD_STORE_DIR = bridgePass;
    };
  };

  systemd.sockets.protonmail-imap-hermes = {
    description = "Proton Mail IMAP proxy for Hermes";
    wantedBy = [ "sockets.target" ];
    listenStreams = [ "${hermesGateway}:${toString imapPort}" ];
    socketConfig = {
      FreeBind = true;
      Accept = false;
    };
  };

  systemd.services.protonmail-imap-hermes = {
    description = "Proton Mail IMAP proxy for Hermes";
    requires = [
      "protonmail-imap-hermes.socket"
      "protonmail-bridge.service"
    ];
    after = [
      "protonmail-imap-hermes.socket"
      "protonmail-bridge.service"
    ];
    serviceConfig = {
      ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd 127.0.0.1:${toString imapPort}";
      NoNewPrivileges = true;
      PrivateTmp = true;
    };
  };

  system.activationScripts.protonmail-bridge-tls = lib.stringAfter [ "users" ] ''
    ${ensureTls}
  '';

  system.activationScripts.hermes-himalaya-config-dir = lib.stringAfter [ "users" ] ''
    if getent passwd hermes >/dev/null; then
      install -d -m 0700 -o hermes -g hermes ${himalayaDir}
    fi
  '';
  system.activationScripts.setupSecrets.deps = [ "hermes-himalaya-config-dir" ];

  services.hermes-agent.extraPackages = [ protonMail ];
  services.hermes-agent.hermesHomeFiles."skills/proton-mail/SKILL.md" = protonMailSkill;

  assertions = [
    {
      assertion = !(lib.elem imapPort config.networking.firewall.allowedTCPPorts);
      message = "Proton Mail Bridge IMAP stays off allowedTCPPorts";
    }
    {
      assertion = !(lib.elem smtpPort config.networking.firewall.allowedTCPPorts);
      message = "Proton Mail Bridge SMTP stays off allowedTCPPorts";
    }
  ];
}
