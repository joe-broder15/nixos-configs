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
