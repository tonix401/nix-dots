--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/Configuring/Basics/Window-Rules/
-- and https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/

hl.window_rule({
  name           = "suppress-maximize-events",
  match          = { class = ".*" },
  suppress_event = "maximize",
})

hl.window_rule({
  -- Fix some dragging issues with XWayland
  name     = "fix-xwayland-drags",
  match    = {
    class      = "^$",
    title      = "^$",
    xwayland   = true,
    float      = true,
    fullscreen = false,
    pin        = false,
  },

  no_focus = true,
})

-- Quickshell menus (start menu, clipboard, emoji, …) appear instantly, without the layer fade
hl.layer_rule({
  name    = "quickshell-menus-no-anim",
  match   = { namespace = "^quickshell-menu$" },
  no_anim = true,
})

-- The sidebar slides itself in (SidePanel.qml); its edge strip is invisible
hl.layer_rule({
  name    = "quickshell-sidebar-no-anim",
  match   = { namespace = "^quickshell-sidebar(-edge)?$" },
  no_anim = true,
})

-- The voice assistant's pieces (quickshell/VoiceWindow.qml): a transparent floating window on every workspace, drawn without Hyprland's border, shadow and blur (blur would frost the empty area around the bubbles); it also registers this rule itself at startup
hl.window_rule({
  name  = "quickshell-voice",
  match = { title = "^voice-assistant$" },

  float            = true,
  pin              = true,
  no_initial_focus = true,
  border_size      = 0,
  no_shadow        = true,
  no_blur          = true,
})

-- File Roller's progress popups (Compress/Extract from Nemo's context menu via nemo-fileroller)
hl.window_rule({
  name  = "fileroller-progress-float",
  match = { class = "^org\\.gnome\\.FileRoller$" },

  float  = true,
  center = true,
})

-- Nemo's own copy/move/trash progress window ("File Operations", from nemo-progress-ui-handler)
hl.window_rule({
  name  = "nemo-progress-float",
  match = { class = "^nemo$", title = "^File Operations$" },

  float  = true,
  center = true,
})

-- nemo-media's windows (View Metadata, Convert… dialogs, operation progress); the class is nemo-media (set in nemo-media.py) or .nemo-media-wrapped (the Nix wrapper's name)
hl.window_rule({
  name  = "nemo-media-float",
  match = { class = "^\\.?nemo-media(-wrapped)?$" },

  float  = true,
  center = true,
})

-- imv as Nemo's image preview (Space, nemo/media.nix): a big floating window
hl.window_rule({
  name  = "imv-preview-float",
  match = { class = "^imv$" },

  float  = true,
  center = true,
  size   = "(monitor_w*0.8) (monitor_h*0.8)",
})

