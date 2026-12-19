-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/Configuring/Basics/Autostart/

-- The session runs under uwsm, so some things are not started here:
--   env export          uwsm pushes the login env to systemd + D-Bus before Hyprland starts
--   portals             D-Bus-activated units (xdg-desktop-portal{,-hyprland,-gtk}.service)
--   cliphist            cliphist.service
--   hyprpolkitagent     hyprpolkitagent.service, wanted by graphical-session.target
--   fcitx5              XDG autostart (app-org.fcitx.Fcitx5@autostart.service)
-- On NixOS the same holds: programs.hyprland.withUWSM, cliphist/hyprpolkitagent from home.nix.
-- Long-running apps go through `uwsm app --` so each gets its own systemd scope
-- (own cgroup, journal tag) instead of living inside Hyprland's unit. It keeps the PID,
-- so the workspace option below still applies.

local function app(cmd, opts) hl.exec_cmd("uwsm app -- " .. cmd, opts) end

hl.on("hyprland.start", function()
  app("awww-daemon")
  app("qs") -- bar + menus, ~/.config/quickshell
  -- animated ASCII wallpaper over awww, off until set. Its videos are ~384x72, so software decoding:
  -- Qt's VAAPI path (nvidia-vaapi-driver) fails with "vaExportSurfaceHandle failed".
  app("env QT_FFMPEG_DECODING_HW_DEVICE_TYPES= qs -p $HOME/.config/quickshell-wallpaper")
  app("xsettingsd")
  -- obsidian & anki no longer autostart as GUI windows: obsidian-cli was redundant with
  -- git-syncing ~/knowledge directly (vault-sync.timer), and Anki is replaced by the
  -- anki-connect-server systemd user service (headless AnkiConnect API + AnkiWeb sync,
  -- no Qt/GUI). See ~/knowledge/reference/Environment & Tooling.md.
end)
