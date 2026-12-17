local function exec(cmd) return hl.dsp.exec_cmd(cmd) end
-- Apps get their own systemd scope, named like uwsm's (app-Hyprland-<app>-<pid>.scope); one-shot
-- commands stay on exec. systemd-run instead of `uwsm app`: the same scope without ~120 ms of
-- Python startup per launch. $$ is the launching shell's pid, so each launch gets a fresh name.
local function scoped(cmd)
  local name = (cmd:match("^%S+"):gsub(".*/", ""):gsub("[^%w_.-]", "_"))
  return "systemd-run --user --scope --quiet --slice=app-graphical.slice"
    .. " --unit=app-Hyprland-" .. name .. "-$$.scope --description=" .. name .. " -- " .. cmd
end
local function app(cmd) return hl.dsp.exec_cmd(scoped(cmd)) end
-- Heavy apps start ~2x faster with the CPU unthrottled: hold the performance profile for the first
-- few seconds, then power-profiles-daemon drops back to whatever the bar toggle set.
local function boosted(cmd)
  return hl.dsp.exec_cmd("powerprofilesctl launch -p performance -r 'app startup' sleep 3 & " .. scoped(cmd))
end

-- ── Window ────────────────────────────────────────────────────────────────────

-- Mouse drag / resize
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(),   { mouse = true, desc = "Drag window" })
hl.bind("SUPER + mouse:274", hl.dsp.window.drag(),   { mouse = true, desc = "Drag window" })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, desc = "Resize window" })
hl.bind("SUPER + SHIFT + COMMA", hl.dsp.window.resize(), { mouse = false, desc = "Resize window left" })
hl.bind("SUPER + SHIFT + PERIOD", hl.dsp.window.resize(), { mouse = false, desc = "Resize window right" })

-- Focus direction
hl.bind("SUPER + Left",  hl.dsp.focus({ direction = "left"  }), { desc = "Focus window left" })
hl.bind("SUPER + Right", hl.dsp.focus({ direction = "right" }), { desc = "Focus window right" })
hl.bind("SUPER + Up",    hl.dsp.focus({ direction = "up"    }), { desc = "Focus window up" })
hl.bind("SUPER + Down",  hl.dsp.focus({ direction = "down"  }), { desc = "Focus window down" })

-- Close / kill
hl.bind("SUPER + Q",       hl.dsp.window.close(),  { desc = "Close window" })
hl.bind("SUPER + ALT + Q", exec("hyprctl kill"),   { desc = "Kill window (pick with cursor)" })

-- Float / fullscreen / pin
hl.bind("SUPER + ALT + T", hl.dsp.window.float({ action = "toggle" }),              { desc = "Toggle floating" })
hl.bind("SUPER + F",       hl.dsp.window.fullscreen_state({ internal = 3, client = 3, action = "toggle" }),  { desc = "Toggle fullscreen" })
hl.bind("SUPER + ALT + F", hl.dsp.window.fullscreen_state({ internal = 0, client = 3, action = "toggle" }),  { desc = "Toggle fullscreen (fake)" })
hl.bind("SUPER + T",       hl.dsp.window.tag({ tag = "full_opacity" }),             { desc = "Toggle transparency" })
-- ── Workspace ─────────────────────────────────────────────────────────────────

-- Workspace n is n on the focused monitor's numbers (11-19 on a second screen, see workspaces.lua);
-- the other monitors follow on their own.

-- Navigate left / right
hl.bind("SUPER + mouse_up",   function() linked.step(1) end,  { mouse = true, desc = "Next workspace" })
hl.bind("SUPER + mouse_down", function() linked.step(-1) end, { mouse = true, desc = "Previous workspace" })
-- Three-finger swipe on the touchpad: fingers left = next, right = previous (content follows the
-- fingers). Steps once per swipe through linked.step, unlike the built-in "workspace" swipe, which
-- would walk Hyprland's own workspace order past 9 and out of the monitor's slot.
hl.gesture({ fingers = 3, direction = "left",  action = function() linked.step(1) end })
hl.gesture({ fingers = 3, direction = "right", action = function() linked.step(-1) end })

-- Navigate to specific workspace
for i = 1, 9 do
    hl.bind("SUPER + " .. i,              function() hl.dispatch(hl.dsp.focus({ workspace = linked.here(i) })) end,                       { desc = "Go to workspace " .. i })
    hl.bind("SUPER + ALT + " .. i,        function() hl.dispatch(hl.dsp.window.move({ workspace = linked.here(i), follow = true })) end,  { desc = "Move window to workspace " .. i })
    hl.bind("CTRL + SUPER + ALT + " .. i, function() hl.dispatch(hl.dsp.window.move({ workspace = linked.here(i), follow = false })) end, { desc = "Send window to workspace " .. i })
end

-- Scratchpad / special
hl.bind("SUPER + S",         hl.dsp.workspace.toggle_special("scratchpad"),                           { desc = "Toggle scratchpad" })
hl.bind("SUPER + mouse:275", hl.dsp.workspace.toggle_special("scratchpad"),                           { mouse = true, desc = "Toggle scratchpad" })
hl.bind("SUPER + ALT + S",  hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }), { desc = "Send window to scratchpad" })

-- ── Media ─────────────────────────────────────────────────────────────────────
local nextTrack = [[playerctl next || playerctl position `bc <<< "100 * $(playerctl metadata mpris:length) / 1000000 / 100"`]]
-- backlight (laptop panel, or monitor over DDC/CI), dimming further below 0 (~/.config/quickshell/Monitor.qml)
hl.bind("XF86MonBrightnessUp",   exec("qs ipc call brightness change 8"),  { locked = true, repeating = true, desc = "Increase brightness" })
hl.bind("XF86MonBrightnessDown", exec("qs ipc call brightness change -8"), { locked = true, repeating = true, desc = "Decrease brightness" })
hl.bind("XF86AudioNext",  exec(nextTrack),              { locked = true, desc = "Next track" })
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
hl.bind("XF86AudioPrev",  exec("playerctl previous"),   { locked = true, desc = "Previous track" })
hl.bind("XF86AudioPlay",  exec("playerctl play-pause"), { locked = true, desc = "Play / pause" })
hl.bind("XF86AudioPause", exec("playerctl play-pause"), { locked = true, desc = "Play / pause" })

-- ── Apps ──────────────────────────────────────────────────────────────────────
hl.bind("SUPER + Return",  app("kitty"),                { desc = "Open terminal" })
hl.bind("SUPER + E",       app("nemo"),                 { desc = "Open file manager" })
hl.bind("SUPER + W",       boosted("chromium"),         { desc = "Open browser" })
hl.bind("SUPER + ALT + W", boosted("chromium --incognito"), { desc = "Open browser (incognito)" })

-- ── Menus (Quickshell, ~/.config/quickshell/menus) ────────────────────────────
hl.bind("SUPER + K",      exec("qs ipc call menu toggle keybinds"),  { desc = "Keybind reference" })
hl.bind("SUPER + SPACE",  exec("qs ipc call menu toggle launcher"),  { desc = "App launcher" })
hl.bind("XF86Calculator", exec("qs ipc call menu toggle calculator"), { locked = true, desc = "Calculator" })
hl.bind("SUPER + ESCAPE", exec("qs ipc call menu toggle power"),     { desc = "Power menu" })
hl.bind("SUPER + V",      exec("qs ipc call menu toggle clipboard"), { desc = "Clipboard history" })
hl.bind("SUPER + PERIOD", exec("qs ipc call menu toggle symbols"),   { desc = "Symbol picker (emoji, nerd font, unicode)" })
hl.bind("SUPER + P",      exec("qs ipc call menu toggle wallpaper"), { desc = "Wallpaper picker" })
hl.bind("SUPER + SHIFT + P", exec("qs ipc call menu toggle display"), { desc = "Display arrangement" })
hl.bind("SUPER + D",      exec("qs ipc call widgets toggle"),        { desc = "Toggle desktop widgets" })
hl.bind("SUPER + A",      exec("qs ipc call anki toggle"),           { desc = "Anki review" })
hl.bind("SUPER + M",      exec("qs ipc call voice power"),           { desc = "Voice assistant on/off" })

-- Kitty Cam's soundboard (~/.config/kitty-cam): pads 1–9 into the call, 0 stops them.
-- Only where Kitty Cam is linked (not on the NixOS laptop); bound anyway if Lua can't check.
local function kitty_cam_linked()
    if not io then return true end
    local f = io.open((os.getenv("HOME") or "") .. "/.config/kitty-cam/kitty-cam")
    if f then f:close() end
    return f ~= nil
end
if kitty_cam_linked() then
    for i = 1, 9 do
        hl.bind("CTRL + SUPER + " .. i, exec("~/.config/kitty-cam/kitty-cam --play " .. i), { desc = "Kitty Cam: play sound " .. i })
    end
    hl.bind("CTRL + SUPER + 0", exec("~/.config/kitty-cam/kitty-cam --play stop"), { desc = "Kitty Cam: stop the sounds" })
end
hl.bind("SUPER + L",      exec("hyprlock"),                                              { desc = "Lock screen" })

-- ── Input Method ──────────────────────────────────────────────────────────────
hl.bind("CTRL + SPACE", hl.dsp.global("quickshell:cycleInputMethod"), { desc = "Cycle input method" }) -- ~/.config/quickshell/Ime.qml

-- ─── Utils ────────────────────────────────────────────────────────────────────
hl.bind("SHIFT + SUPER + S", exec("~/.config/hypr/scripts/screenshot.py"), { desc = "Screenshot" })
hl.bind("SHIFT + SUPER + C", exec("hyprpicker | wl-copy"),                  { desc = "Pick color to clipboard" })
