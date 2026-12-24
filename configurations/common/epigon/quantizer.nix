{ pkgs }:
pkgs.stdenv.mkDerivation {
  pname = "epigon-llama-quantize";
  version = "9c6a37dab2ee";
  src = pkgs.fetchurl {
    url = "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/9c6a37dab2ee86d34a054ec69a984fc26c108d56";
    name = "llama.cpp.tar.gz";
    hash = "sha256-2VD6FIjek5JDsSdXi6Pn5fikqVBS8alvAXhCJ5FTHTE=";
  };
  nativeBuildInputs = [ pkgs.cmake ];
  cmakeFlags = [
    "-DBUILD_SHARED_LIBS=OFF"
    "-DGGML_NATIVE=OFF"
    "-DLLAMA_CURL=OFF"
    "-DLLAMA_BUILD_TESTS=OFF"
    "-DLLAMA_BUILD_SERVER=OFF"
    "-DLLAMA_BUILD_EXAMPLES=OFF"
    "-DLLAMA_BUILD_TOOLS=ON"
  ];
  buildPhase = ''
    runHook preBuild
    cmake --build . --target llama-quantize --parallel "$NIX_BUILD_CORES"
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/llama-quantize "$out/bin/llama-quantize"
    runHook postInstall
  '';
}
