# Applies the flake in ~/nix-dots/nixos to this machine (the config named after the hostname).
#   nix-apply           build and switch to it now
#   nix-apply boot      switch on the next boot instead (also test, build, dry-build)
#   nix-apply update    update the flake inputs first, then switch
flake="$HOME/nix-dots/nixos"
# sudo -A asks through the Quickshell prompt, so this works without a terminal too
export SUDO_ASKPASS="${SUDO_ASKPASS:-$HOME/.config/quickshell/scripts/askpass.sh}"

action="${1:-switch}"

# Builds come from a clean git tree, so every generation matches a commit (dry-build changes nothing, so it may run dirty).
# This also catches new, untracked files, which the flake would leave out of the build.
# Commit first; there is no override on purpose.
# `update` checks first and then rewrites flake.lock, so that change is expected and not checked again.
if [[ "$action" != dry-build ]]; then
  dirty="$(git -C "$flake" status --porcelain --untracked-files=all)"
  if [[ -n "$dirty" ]]; then
    echo "nix-apply: $flake has uncommitted changes, commit them first:" >&2
    echo "$dirty" >&2
    exit 1
  fi
fi

if [[ "$action" == update ]]; then
  nix flake update --flake "$flake"
  action=switch
fi

if [[ "$action" == build ]]; then
  # No sudo needed; nix build instead of nixos-rebuild so no result link lands in the current folder
  nix build "$flake#nixosConfigurations.$(hostname).config.system.build.toplevel" --no-link --print-out-paths
elif [[ "$action" == dry-build ]]; then
  nixos-rebuild dry-build --flake "$flake#$(hostname)"
else
  sudo -A nixos-rebuild "$action" --flake "$flake#$(hostname)"
fi
