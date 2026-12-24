{
  pkgs,
  modelsDir,
  gufoBin,
  outputSha256,
}:
let
  name = "epigon-alpha";
  context = 262144;
  directory = "${modelsDir}/${name}";
  repo = "Provider/NemoChonk-Nano-95B-A7B-Uncensored-Epigon-Delphinus-Alpha-RPG-GameMaster-GGUF";
  revision = "8bef0d78f091a7021014c3053ff5c4a77bd4ea05";
  filename = "NemoChonk-Nano-95B-A7B-Uncensored-Epigon-Delphinus-Alpha-MXFP4_MOE.gguf";
  quantizer = import ./quantizer.nix { inherit pkgs; };
  recipe = builtins.substring 0 16 (builtins.hashString "sha256" (
    builtins.toJSON [
      revision
      quantizer.version
      (builtins.hashFile "sha256" ./tensor-types.txt)
    ]
  ));
  release = "${directory}/converted-${recipe}";
in
{
  inherit name release context;
  prepare = pkgs.writeShellApplication {
    name = "gufo-epigon-prepare";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.python3
    ];
    runtimeEnv = {
      EPIGON_DIR = directory;
      EPIGON_RELEASE = release;
      EPIGON_REVISION = revision;
      EPIGON_SOURCE_BYTES = "58024536736";
      EPIGON_SOURCE_SHA = "56ef413f679304489389d1bd42401a3562816add239511d782361cbc0f65c04b";
      EPIGON_OUTPUT_RESERVE_BYTES = "58000000000";
      EPIGON_OUTPUT_SHA = if outputSha256 == null then "" else outputSha256;
      EPIGON_URL = "https://huggingface.co/${repo}/resolve/${revision}/${filename}";
      EPIGON_QUANTIZER = "${quantizer}/bin/llama-quantize";
      EPIGON_VERIFIER = "${./verify-gguf.py}";
      EPIGON_TYPE_MAP = "${./tensor-types.txt}";
    };
    text = builtins.readFile ./prepare.sh;
  };
  serve = pkgs.writeShellScript "gufo-epigon-serve" ''
    if [[ ! -s "${release}/model.gguf" || ! -s "${release}/model.sha256" ]]; then
      echo "Epigon is not prepared. Run: sudo systemctl start gufo-epigon-model.service" >&2
      exit 1
    fi
    exec ${gufoBin} serve --host 127.0.0.1 --port "$1" llm \
      --model "${release}/model.gguf" --served-model-name "${name}" \
      --sessions 1 --context ${toString context} --speculative off --reasoning-effort low
  '';
}
