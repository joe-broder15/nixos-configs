# comfy-cli on cyclops, against the ComfyUI unit in ./comfyui.nix.
# Imported by configurations/cyclops/configuration.nix only.
#
# The package and the wrapper (workspace, local server, telemetry) are
# configurations/cyclops/comfy-cli-package.nix.
#
# `comfy node install` and the other node and update commands shell out to
# pip or uv at runtime and install into a workspace interpreter. That fights
# this declarative setup. Custom nodes belong in Nix, the way
# ComfyUI-Qwen-TTS is pinned in ./comfyui.nix.
#
# The login user on this host is `user` (configurations/common/server.nix).
# The service user and group are both `comfyui`, and the nixpkgs module
# creates /var/lib/comfyui with StateDirectoryMode 0700, so a group member
# cannot reach models/ until that mode allows group traversal. Model
# directories are 2775 and setgid, group comfyui, so files created there
# stay in that group and the service can read them. The directory list is
# ComfyUI 0.45.4 folder_paths.py. A subdirectory created later under models/
# inherits the setgid bit; its mode still follows the creator's umask.
{
  lib,
  pkgs,
  ...
}:

let
  dataDir = "/var/lib/comfyui";
  modelDir = "${dataDir}/models";
  modelSubdirs = [
    "audio_encoders"
    "background_removal"
    "checkpoints"
    "classifiers"
    "clip"
    "clip_vision"
    "configs"
    "controlnet"
    "detection"
    "diffusers"
    "diffusion_models"
    "embeddings"
    "frame_interpolation"
    "geometry_estimation"
    "gligen"
    "hypernetworks"
    "latent_upscale_models"
    "loras"
    "model_patches"
    "optical_flow"
    "photomaker"
    "style_models"
    "t2i_adapter"
    "text_encoders"
    "unet"
    "upscale_models"
    "vae"
    "vae_approx"
  ];
  modelPaths = [ modelDir ] ++ map (name: "${modelDir}/${name}") modelSubdirs;
  comfy-cli = pkgs.callPackage ./comfy-cli-package.nix { };
in
{
  environment.systemPackages = [ comfy-cli ];

  users.users.user.extraGroups = [ "comfyui" ];

  systemd.services.comfyui.serviceConfig.StateDirectoryMode = lib.mkForce "0750";

  systemd.tmpfiles.settings."10-comfyui-models" = lib.genAttrs modelPaths (_path: {
    d = {
      user = "comfyui";
      group = "comfyui";
      mode = "2775";
    };
  });
}
