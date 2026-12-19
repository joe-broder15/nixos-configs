{
  pkgs,
  hermesAgent,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  llmBaseUrl = "http://cyclops.local:8080/v1";
  asrUrl = "http://cyclops.local:8092/v1";
  ttsUrl = "http://cyclops.local:8093/v1";
  ttsModel = "qwen3-tts";
  ttsVoice = "ryan";

  gufoTtsScript = pkgs.writeShellScript "gufo-tts" ''
        exec ${pkgs.python3}/bin/python3 -c '
    import json, sys, urllib.error, urllib.request

    input_path, output_path, voice, model, response_format = sys.argv[1:6]
    with open(input_path, encoding="utf-8") as fh:
        text = fh.read()
    body = json.dumps({
        "model": model,
        "voice": voice,
        "input": text,
        "response_format": response_format,
    }).encode()
    request = urllib.request.Request(
        "${ttsUrl}/audio/speech",
        data=body,
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=120) as response, open(output_path, "wb") as out:
            out.write(response.read())
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")
        sys.stderr.write("gufo tts HTTP %s: %s\n" % (exc.code, detail))
        sys.exit(1)
    except urllib.error.URLError as exc:
        sys.stderr.write("gufo tts request failed: %s\n" % exc.reason)
        sys.exit(1)
    except OSError as exc:
        sys.stderr.write("gufo tts io failed: %s\n" % exc)
        sys.exit(1)
    ' "$1" "$2" "$3" "$4" "$5"
  '';
in
{
  imports = [ hermesAgent.homeManagerModules.default ];

  programs.hermes-agent = {
    enable = true;
    package = hermesAgent.packages.${system}.default;
  };

  services.hermes-agent = {
    enable = true;
    package = hermesAgent.packages.${system}.default;

    settings = {
      model = {
        provider = "custom";
        default = "Qwen4-35B-A3B";
        base_url = llmBaseUrl;
        api_key = "local";
        context_length = 524288;
      };

      agent.reasoning_effort = "xhigh";

      tts = {
        provider = "gufo";
        providers = {
          gufo = {
            command = "${gufoTtsScript} '{input_path}' '{output_path}' '{voice}' '{model}' '{format}'";
            voice = ttsVoice;
            model = ttsModel;
            voice_compatible = true;
            output_format = "wav";
          };
        };
      };

      stt = {
        provider = "openai";
        openai = {
          base_url = asrUrl;
          api_key = "local";
          model = "qwen3-asr";
        };
      };
    };
  };
}
