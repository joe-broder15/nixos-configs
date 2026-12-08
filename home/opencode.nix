{
  lib,
  pkgs,
  ...
}:

{
  # programs.opencode uses pkgs.opencode from this flake's nixpkgs pin (2.4.1).
  # OpenCode 2 reads providers/package/settings from opencode.json and the
  # theme from cli.json. The v1 keys were provider, npm, options, and tui.json.
  programs.opencode = {
    enable = true;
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
      # Port 8080 is the gufo LLM unit on cyclops (configurations/common/
      # ai-stack.nix). The model key is the served model name, which is the id
      # GET /v1/models returns.
      # Left out: the embedding, rerank, ASR and TTS gufo units, which are not
      # chat models.
      providers.gufo = {
        name = "gufo (cyclops)";
        # v2 package id for the npm package @ai-sdk/openai-compatible.
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://cyclops.local:8080/v1";
        # Qwen4 reads reasoning effort from the chat template
        # (chat_template_kwargs.reasoning_effort: xhigh, high, low, off).
        # OpenCode 2.4.1 has no model `options` key. Model `settings` are the
        # provider options: they are sent as providerOptions["gufo"]
        # (the provider id before the first dot). @ai-sdk/openai-compatible
        # 2.0.41 copies unknown keys from that object into the chat body.
        # `reasoningEffort` is a known option and would become a top-level
        # reasoning_effort instead, so it is not set. `body` is also left
        # unset: the fetch path merges it on top of the SDK body, and a
        # variant that updated only one of the two would leave the other
        # effort in the request.
        # A selected variant is deep-merged onto these settings. The effort
        # is a string, so the variant replaces it rather than keeping both.
        # capabilities.reasoning is left unset. OpenCode would spell those
        # variants as reasoningEffort and merge that in beside this object.
        models."Qwen4-35B-A3B" =
          let
            reasoning = effort: {
              chat_template_kwargs.reasoning_effort = effort;
            };
          in
          {
            name = "Qwen4-35B-A3B";
            # Preset ctx-size in configurations/common/ai-stack.nix.
            # OpenCode's default window is smaller. The model card allows
            # 262144 reasoning tokens. That output plus an equal input budget
            # is the whole 524288 context, so both fit and 262144 tokens stay
            # available for the prompt. A primary request also keeps 1% of
            # the window as headroom and shrinks max output if the prompt is
            # larger than the remainder.
            limit = {
              context = 524288;
              output = 262144;
            };
            # Default when the model is selected with no variant.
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
      };
      # Second cyclops LLM: the abliterated Qwen4 unit on port 8084
      # (configurations/common/ai-stack.nix). Same chat template as the
      # official model. The server context is 262144, so the window is that
      # size and the output cap is half of it. The default model stays
      # xai/grok-4.7. This model has not been run in gufo.
      providers.gufo-abliterated = {
        name = "gufo abliterated (cyclops)";
        package = "aisdk:@ai-sdk/openai-compatible";
        settings.baseURL = "http://cyclops.local:8084/v1";
        models."qwen4-35b-a3b-abliterated-q4" =
          let
            reasoning = effort: {
              chat_template_kwargs.reasoning_effort = effort;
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
      };
    };
    cli.theme.name = "dracula";
  };
}
