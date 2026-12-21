{
  lib,
  pkgs,
  ...
}:

{
  programs.opencode = {
    enable = true;
    settings = {
      model = "xai/grok-4.7";
      mcp.servers.mcp-nixos = {
        type = "local";
        command = [ (lib.getExe pkgs.mcp-nixos) ];
      };
      providers.gufo = {
        name = "gufo (cyclops)";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://cyclops.local:8080/v1";
        models."Qwen4-35B-A3B" =
          let
            reasoning = effort: {
              reasoningEffort = effort;
            };
          in
          {
            name = "Qwen4-35B-A3B";
            limit = {
              context = 524288;
              output = 262144;
            };
            settings = reasoning "xhigh";
            variants =
              map
                (effort: {
                  id = effort;
                  settings = reasoning effort;
                })
                [
                  "xhigh"
                  "high"
                  "low"
                  "off"
                ];
          };
        models."qwen4-35b-a3b-abliterated-q4" =
          let
            reasoning = effort: {
              reasoningEffort = effort;
            };
          in
          {
            name = "qwen4-35b-a3b-abliterated-q4";
            limit = {
              context = 262144;
              output = 131072;
            };
            settings = reasoning "xhigh";
            variants =
              map
                (effort: {
                  id = effort;
                  settings = reasoning effort;
                })
                [
                  "xhigh"
                  "high"
                  "low"
                  "off"
                ];
          };
        models."NemoChonk-Nano-95B-A7B" =
          let
            reasoning = effort: {
              reasoningEffort = effort;
            };
          in
          {
            name = "NemoChonk-Nano-95B-A7B";
            limit = {
              context = 262144;
              output = 131072;
            };
            settings = reasoning "high";
            variants =
              map
                (effort: {
                  id = effort;
                  settings = reasoning effort;
                })
                [
                  "max"
                  "high"
                  "low"
                ];
          };
      };
    };
    cli.theme.name = "dracula";
  };
}
