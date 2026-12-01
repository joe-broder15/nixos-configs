{
  lib,
  pkgs,
  ...
}:

{
  # pkgs.opencode on this flake's nixpkgs pin is OpenCode 2 (anomalyco/opencode).
  # The binary is opencode. nixpkgs has no opencode2 attribute. Early v2 Nix
  # builds installed that name; upstream moved the program back to opencode.
  # OpenCode 2 reads providers/package/settings from opencode.json and the
  # theme from cli.json. The v1 keys were provider, npm, options, and tui.json.
  programs.opencode = {
    enable = true;
    package = pkgs.opencode;
    settings = {
      model = "xai/grok-4.7";
      # OpenCode 2 keeps servers under mcp.servers. A local server is a stdio
      # process. The command is the wrapped nixpkgs binary, so a session never
      # calls uvx or `nix run`.
      mcp.servers.mcp-nixos = {
        type = "local";
        command = [ (lib.getExe pkgs.mcp-nixos) ];
      };
      # cyclops.local is the static hosts entry in configurations/common/hosts.nix
      # (192.168.1.184), imported by the workstation profile. It is not mDNS.
      # Port 8080 is services.llama-cpp on cyclops. The model key is the router
      # preset section, which is the id GET /v1/models returns.
      # Left out: Qwen3-Embedding-4B (embeddings), Kokoro-82M (speech), Clef
      # (decisions on /v1/systemone, not chat), and whisper.cpp (ASR on its
      # own server, not a router preset).
      providers.llama-cpp = {
        name = "llama.cpp (cyclops)";
        # v2 package id for the npm package @ai-sdk/openai-compatible.
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://cyclops.local:8080/v1";
        models."Inkling-2-Mini" = {
          name = "Inkling-2-Mini";
          # Preset ctx-size. OpenCode's default window is smaller.
          limit.context = 1048576;
        };
      };
    };
    cli.theme.name = "dracula";
  };
}
