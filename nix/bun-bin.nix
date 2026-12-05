{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
}:

let
  # package.json's packageManager is the one Bun version for Nix, CI and Windows. After a bump,
  # scripts/update-bun-hashes.sh writes the hashes below. The Bun hashes workflow runs it on
  # Renovate's branches.
  version = lib.removePrefix "bun@" (lib.importJSON ../package.json).packageManager;
  artifacts = {
    aarch64-darwin = {
      archive = "bun-darwin-aarch64.zip";
      directory = "bun-darwin-aarch64";
      hash = "sha256-wkDX8My5DCY6hJ/NsJt+5iYw2SE0jtaq/ahrnVd7xRA=";
    };
    x86_64-darwin = {
      archive = "bun-darwin-x64.zip";
      directory = "bun-darwin-x64";
      hash = "sha256-UKNJH3Orwv6BZzFxqFdi07wswWgMzsrdmD3pmt93l34=";
    };
    aarch64-linux = {
      archive = "bun-linux-aarch64.zip";
      directory = "bun-linux-aarch64";
      hash = "sha256-uqa7NvUdblhWHgK76oJQOKnfRU9nPW13bou/hvjHhQ4=";
    };
    x86_64-linux = {
      archive = "bun-linux-x64.zip";
      directory = "bun-linux-x64";
      hash = "sha256-v4zL+ysLgBWeD5ptFcVTF63YB3U028YTCj7bUvzLOVw=";
    };
  };
  artifact = artifacts.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation {
  pname = "bun-bin";
  inherit version;

  src = fetchurl {
    name = artifact.archive;
    url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/${artifact.archive}";
    inherit (artifact) hash;
  };

  sourceRoot = ".";
  nativeBuildInputs = [ unzip ];

  installPhase = ''
    runHook preInstall
    install -Dm755 "${artifact.directory}/bun" "$out/bin/bun"
    runHook postInstall
  '';

  meta = {
    description = "Fast JavaScript runtime, bundler, test runner, and package manager";
    homepage = "https://bun.sh";
    license = lib.licenses.mit;
    mainProgram = "bun";
    platforms = builtins.attrNames artifacts;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
