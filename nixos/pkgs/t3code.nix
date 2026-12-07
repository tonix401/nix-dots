# T3 Code built from the upstream GitHub source (flake input t3code-src) instead of nixpkgs' pinned release:
# nixpkgs lags upstream by many versions. Reuses nixpkgs' build recipe and swaps in the newer source.
# `version` must match the tag in the flake input URL (the repo's package.json keeps the previous number until
# the release job bumps it). After bumping the input (`nix flake update t3code-src`), a failed build prints the new pnpmDeps/cargo hash:
# paste it below. The Electron desktop app is dropped from the output (only the `t3` server/CLI stays).
{ pkgs, src, version }:

let
  # nixpkgs' recipe reads `src.name` (resource monitor); a flake input is a bare store path
  srcWithName = { outPath = src; name = "source"; };
  unwrapped = pkgs.t3code.unwrapped.overrideAttrs (old: {
    inherit version;
    src = srcWithName;
    pnpmDeps = pkgs.fetchPnpmDeps {
      inherit (old) pname pnpmWorkspaces;
      inherit version;
      src = srcWithName;
      pnpm = pkgs.pnpm_12;
      fetcherVersion = 5;
      hash = "sha256-OOWOuXgI5fEcdAF+SjJnJW5waKB9vMxHHYk1JtesL1o=";
    };
    # nixpkgs' postPatch also rewrites the vite host default to 127.0.0.1; upstream does that since 0.1.14,
    # so only the SPDX license data step is kept
    postPatch = ''
      mkdir -p .generated/third-party-licenses/spdx/v3.28.0
      cp ${pkgs.spdx-license-list-data.json}/json/details/*.json \
        .generated/third-party-licenses/spdx/v3.28.0
    '';
    # The src has no release tag attribute
    meta = old.meta // { changelog = "https://github.com/pingdotgg/t3code/releases/tag/v${version}"; };
    postFixup = (old.postFixup or "") + ''
      rm -f $out/bin/t3code-desktop
      rm -rf $out/share/applications
    '';
  });
  # nixpkgs' resource-monitor.nix with this version's cargoHash
  monitor = pkgs.rustPlatform.buildRustPackage {
    pname = "t3code-resource-monitor";
    inherit version;
    src = srcWithName;
    sourceRoot = "source/native/resource-monitor";
    cargoHash = "sha256-QartZALjE2BxgfKcV3CJjtG6oSNE/Vcbz2ESx1UrRbk=";
    meta.mainProgram = "t3-resource-monitor";
  };
in
pkgs.t3code.override {
  t3code-unwrapped = unwrapped;
  t3code-resource-monitor = monitor;
  # Agents come from the user's own profile; the default would compile codex from source
  enableCodex = false;
}
