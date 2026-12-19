{ config, lib, pkgs, goose, ... }:

let
  dots = "${config.home.homeDirectory}/nix-dots";
  # Out-of-store links keep the files writable, so matugen can regenerate colors
  link = name: { source = config.lib.file.mkOutOfStoreSymlink "${dots}/${name}"; };
  # The Anki GUI and anki-connect-server lock the same collection, so the GUI runs with the server
  # (and its sync timer) stopped and brings them back when it exits.
  # Tools for anki/yomitan_core.py (audio): a local Mandarin voice and the mp3 encoder
  piperVoice = pkgs.runCommand "piper-voice-zh_CN-huayan-medium" { } ''
    mkdir $out
    ln -s ${pkgs.fetchurl {
      url = "https://huggingface.co/rhasspy/piper-voices/resolve/main/zh/zh_CN/huayan/medium/zh_CN-huayan-medium.onnx";
      sha256 = "0g8gpqqf42s2299pc53s663ixhcrcqx4v94fabyjdfyaz1xr2acr";
    }} $out/zh_CN-huayan-medium.onnx
    ln -s ${pkgs.fetchurl {
      url = "https://huggingface.co/rhasspy/piper-voices/resolve/main/zh/zh_CN/huayan/medium/zh_CN-huayan-medium.onnx.json";
      sha256 = "0ax8ssg94h0sngdy61zv1f203mvdjhsjp0i5wfcwr32aa12xq8fm";
    }} $out/zh_CN-huayan-medium.onnx.json
  '';
  yomitanEnv = {
    YOMITAN_PIPER = lib.getExe pkgs.piper-tts;
    YOMITAN_PIPER_MODEL = "${piperVoice}/zh_CN-huayan-medium.onnx";
    YOMITAN_FFMPEG = lib.getExe' pkgs.ffmpeg-headless "ffmpeg";
  };
  # Quickshell with QtMultimedia (MediaPlayer/VideoOutput), for the ASCII video wallpaper
  # (quickshell-wallpaper/). Same nixpkgs, so the Qt versions match.
  quickshell = pkgs.symlinkJoin {
    name = "quickshell-with-multimedia";
    paths = [ pkgs.quickshell ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for b in $out/bin/*; do
        wrapProgram "$b" \
          --prefix QML_IMPORT_PATH : ${pkgs.qt6.qtmultimedia}/lib/qt-6/qml \
          --prefix QT_PLUGIN_PATH : ${pkgs.qt6.qtmultimedia}/lib/qt-6/plugins
      done
    '';
  };
  ankiGui = pkgs.writeShellScript "anki-gui" ''
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}") yomitanEnv)}
    ctl=${pkgs.systemd}/bin/systemctl
    $ctl --user stop anki-connect-sync.timer anki-connect-server.service
    trap '$ctl --user start anki-connect-server.service anki-connect-sync.timer' EXIT
    ${config.home.homeDirectory}/.nix-profile/bin/anki "$@"
  '';
in
{
  imports = [ ./nemo/media.nix ];

  home.username = "tom";
  home.homeDirectory = "/home/tom";
  # home.stateVersion is per machine, in hosts/<hostname>/default.nix

  xdg.configFile = lib.genAttrs [
    "btop"
    "cat" # the kitty cat's rig, read by quickshell (components/Cat.qml, CatTester.qml)
    "fastfetch"
    "fcitx5"
    "gtk-3.0"
    "gtk-4.0"
    "hypr"
    "kitty"
    "matugen"
    "nano/qml.nanorc"
    "nano/tsx.nanorc"
    "quickshell"
    "quickshell-wallpaper" # the ASCII wallpaper engine, its own qs instance
    "starship.toml"
    "xdg-terminals.list" # kitty for Terminal=true apps, which uwsm opens through xdg-terminal-exec
    "zsh"
  ] link // {
    # iwgtk's tray indicator (its package autostarts `iwgtk -i`) repeats the bar's network block and
    # floods the quickshell log with tray-property warnings; right-clicking that block still opens iwgtk.
    "autostart/iwgtk-indicator.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=iwgtk
      Hidden=true
    '';

    # nano/nanorc includes syntax files from /usr/share (Arch); here they're in the store, so this copy
    # has the paths swapped (edits to it need a rebuild). nixpkgs' nanorc is from 2020 and has no jsx,
    # so the definitions come from nano-syntax-highlighting, the project Arch packages.
    "nano/nanorc".text =
      let
        syntax = pkgs.fetchFromGitHub {
          owner = "galenguyer";
          repo = "nano-syntax-highlighting";
          rev = "ce0e7100dc9af181c258c5eb244b9d39e84e9936";
          hash = "sha256-fJ4fleEXTz0MtVB9iqBbjFylhxh/K/pQ/YEPkAlx7GA=";
        };
      in
      builtins.replaceStrings
        [ "/usr/share/nano/" "/usr/share/nano-syntax-highlighting/" ]
        [ "${pkgs.nano}/share/nano/" "${syntax}/" ]
        (builtins.readFile ../nano/nanorc);
  };

  # Claude Code and Hermes are `nix profile` apps, so their config is not managed here: it lives in
  # the knowledge vault, linked by ~/knowledge/scripts/link-agent-config.sh.
  home.file = {
    # VSCode (a profile app) rewrites its settings, so the link stays writable
    ".config/Code/User/settings.json" = link "vscode/settings.json";
    # zsh reads the rest of its config from ~/.config/zsh
    ".zshenv".text = ''
      export ZDOTDIR="$HOME/.config/zsh"
      source "$ZDOTDIR/.zshenv"
    '';
  };

  # The zsh plugins box-dots/zsh/.zshrc loads, at ~/.local/share/zsh/plugins/<name>/<name>.zsh (Arch
  # has them at /usr/share/zsh/plugins)
  xdg.dataFile = lib.mapAttrs' (name: dir: lib.nameValuePair "zsh/plugins/${name}" { source = dir; }) {
    zsh-autosuggestions = "${pkgs.zsh-autosuggestions}/share/zsh/plugins/zsh-autosuggestions";
    zsh-syntax-highlighting = "${pkgs.zsh-syntax-highlighting}/share/zsh-syntax-highlighting";
    zsh-history-substring-search = "${pkgs.zsh-history-substring-search}/share/zsh/plugins/zsh-history-substring-search";
    zsh-abbr = "${pkgs.zsh-abbr}/share/zsh/zsh-abbr";
    fzf-tab = "${pkgs.zsh-fzf-tab}/share/fzf-tab";
  };

  # Launcher entries for the quickshell menus (quickshell/menus); the launcher itself and the share
  # menu (opened by the portal) are left out.
  xdg.desktopEntries = lib.mapAttrs' (menu: e: lib.nameValuePair "quickshell-${menu}" {
    inherit (e) name icon comment;
    exec = "qs ipc call menu open ${menu}";
    terminal = false;
    categories = [ "Utility" ];
  }) {
    display = { name = "Display Arrangement"; icon = "video-display"; comment = "Arrange, mirror or turn off monitors"; };
    wallpaper = { name = "Wallpaper Picker"; icon = "preferences-desktop-wallpaper"; comment = "Pick a wallpaper and regenerate the colors"; };
    emoji = { name = "Emoji Picker"; icon = "face-smile"; comment = "Search and copy an emoji"; };
    nerdfont = { name = "Nerd Font Picker"; icon = "preferences-desktop-font"; comment = "Search and copy a Nerd Font glyph"; };
    keybinds = { name = "Keybind Reference"; icon = "preferences-desktop-keyboard-shortcuts"; comment = "List the Hyprland keybinds"; };
    clipboard = { name = "Clipboard History"; icon = "edit-paste"; comment = "Paste from the clipboard history"; };
    power = { name = "Power Menu"; icon = "system-shutdown"; comment = "Shut down, reboot, lock or log out"; };
  } // {
    # ntopng is a web UI (services.ntopng in common.nix), so the entry opens it in the default browser
    ntopng = {
      name = "ntopng";
      genericName = "Network Traffic Monitor";
      comment = "Live and historical network traffic dashboard";
      icon = "network-wired";
      exec = "xdg-open http://localhost:3000";
      terminal = false;
      categories = [ "Network" "Monitor" ];
    };
  };

  # Shadows the profile's anki.desktop: ~/.local/share/applications beats every profile in XDG_DATA_DIRS,
  # while an xdg.desktopEntries one would land in the per-user profile, behind ~/.nix-profile.
  home.file.".local/share/applications/anki.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Anki
    GenericName=Flashcards
    Icon=anki
    Exec=${ankiGui} %f
    Terminal=false
    Categories=Education;Languages;
    MimeType=application/x-apkg;application/x-anki;application/x-colpkg;
  '';

  # The Yomitan note hooks as an Anki add-on (the headless server runs them through anki-connect-server-yomitan)
  home.file.".local/share/Anki2/addons21/yomitan_hooks".source = pkgs.runCommand "anki-addon-yomitan-hooks" { } ''
    mkdir $out
    cp ${./anki/addon/__init__.py} $out/__init__.py
    cp ${./anki/yomitan_core.py} $out/yomitan_core.py
  '';

  programs.git = {
    enable = true;
    settings.user = {
      name = "tom";
      email = "77272659+tonix401@users.noreply.github.com"; # GitHub noreply, keeps the real address out of commits
    };
    # nix-dots/.gitattributes marks the matugen output with this filter: git compares the committed
    # default instead of the live colors, so wallpaper changes never show up as changes.
    # To update a default: git -c filter.matugen.clean=cat add <file>
    # %f is relative for the git CLI but absolute for libraries like gitoxide (starship's git_status),
    # so ls-files turns either form into the repo-relative path that git show needs.
    settings.filter.matugen.clean = ''git show "HEAD:$(git ls-files --full-name -- %f)"'';
    settings.init.defaultBranch = "main";
    # git push on a new branch creates the remote branch and tracks it, no --set-upstream needed
    settings.push.autoSetupRemote = true;
    # The course GitLab uses an access token: `store` keeps it in ~/.git-credentials (plain text, mode 600)
    # after the first `git fetch` asks for it. Only for this host, so github.com still uses gh.
    settings.credential."https://gitlab.banzhaf.one".helper = "store";
  };

  # GitHub CLI; also git's credential helper for github.com, so git push uses the `gh auth login` token
  # (the login itself lives in ~/.config/gh/hosts.yml, which home-manager leaves alone)
  programs.gh.enable = true;

  programs.firefox = {
    enable = true;
    # The new XDG location, where Firefox already keeps its profile (~/.mozilla only has native messaging hosts)
    configPath = "${config.xdg.configHome}/mozilla/firefox";
    # Proton Pass is the password manager: switch off the built-in one
    policies.PasswordManagerEnabled = false;
    policies.OfferToSaveLogins = false;
    policies.SearchEngines.Default = "DuckDuckGo";
    # Force-installed extensions (enterprise policy), fetched from addons.mozilla.org by slug
    policies.ExtensionSettings = let
      forced = slug: {
        installation_mode = "force_installed";
        install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
      };
    in {
      "uBlock0@raymondhill.net" = forced "ublock-origin";
      "78272b6fa58f4a1abaac99321d503a20@proton.me" = forced "proton-pass";
      "{6b733b82-9261-47ee-a595-2dda294a4d08}" = forced "yomitan";
      "myallychou@gmail.com" = forced "youtube-recommended-videos"; # Unhook
    };
  };

  # Session services, started with graphical-session.target (which uwsm brings up with Hyprland)
  services.cliphist.enable = true; # clipboard history for the quickshell clipboard menu
  services.hyprpolkitagent.enable = true;

  # Dank Calendar, hidden in the background: the backend the quickshell widgets (WeekCalendar,
  # TodoList, HabitTracker) talk to over $XDG_RUNTIME_DIR/dankcal-<pid>.sock, and the window
  #  opens to add accounts. Same as the package's own unit, which can't be enabled here.
  systemd.user.services.dcal = {
    Unit = {
      Description = "Dank Calendar";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.dux-calendar}/bin/dcal run --session --hidden";
      Restart = "on-failure";
      RestartSec = 2;
      Slice = "app.slice";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # T3 Code server (pkgs/t3code.nix), reachable only on the tailnet address (port 3773). Pair clients with
  # `t3 auth pairing create`; agents (claude, codex) come from the user/system profile.
  systemd.user.services.t3code = {
    Unit = {
      Description = "T3 Code server";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      ExecStart = pkgs.writeShellScript "t3code-serve" ''
        export T3CODE_HOST=$(${lib.getExe pkgs.tailscale} ip -4 | head -n1)
        [ -n "$T3CODE_HOST" ] || exit 1
        exec ${pkgs.t3code-latest}/bin/t3 serve
      '';
      Environment = [
        "T3CODE_PORT=3773"
        "T3CODE_TELEMETRY_ENABLED=false"
        "DO_NOT_TRACK=1"
        "PATH=%h/.nix-profile/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin"
      ];
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Reports whether a T3 agent is running here (port 3774, tailnet only); the bar's red dot
  # (quickshell/modules/T3Agents.qml) polls it on nixbox and nixtop.
  systemd.user.services.t3-status = {
    Unit = {
      Description = "T3 Code agent status for the bar";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      ExecStart = "${pkgs.python3}/bin/python3 ${./scripts/t3-status.py}";
      Environment = [ "PATH=${lib.makeBinPath [ pkgs.tailscale ]}" ];
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Anki without the app: anki-connect-server serves the collection on AnkiConnect's API and syncs
  # it with AnkiWeb (pkgs/anki-connect-server.nix). Its settings and the AnkiWeb login are in
  # ~/.config/anki-connect-server/env (chmod 600, ANKICONNECT_COLLECTION_PATH, _PORT, _BIND,
  # _ANKIWEB_USER, _ANKIWEB_PASS), kept out of the repo and the store; it doesn't start until that exists.
  # Template: pkgs/anki-connect-server.env.example.
  systemd.user.services.anki-connect-server = {
    Unit = {
      Description = "Headless AnkiConnect-compatible API server (no Qt/GUI)";
      ConditionPathExists = "%h/.config/anki-connect-server/env";
    };
    Service = {
      Type = "simple";
      EnvironmentFile = "%h/.config/anki-connect-server/env";
      ExecStart = "${pkgs.callPackage ./pkgs/anki-connect-server.nix { }}/bin/anki-connect-server-yomitan api";
      Environment = lib.mapAttrsToList (k: v: "${k}=${v}") yomitanEnv;
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.anki-connect-sync = {
    Unit = {
      Description = "Trigger an anki-connect-server sync to AnkiWeb";
      After = [ "anki-connect-server.service" ];
      Requires = [ "anki-connect-server.service" ];
    };
    Service = {
      Type = "oneshot";
      # Without the JSON content type the server answers 422 (curl -d sends it as a form)
      ExecStart = ''${pkgs.curl}/bin/curl -sf -H "Content-Type: application/json" -X POST http://127.0.0.1:8765/api -d '{"action":"sync","version":6}' '';
    };
  };
  systemd.user.timers.anki-connect-sync = {
    Unit.Description = "Periodically trigger an anki-connect-server sync";
    Timer = {
      OnBootSec = "5min";
      OnUnitActiveSec = "30min";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # Dark mode for everything that asks the portal (libadwaita, Qt 6.5+, Electron, browsers): the gtk
  # portal answers org.freedesktop.appearance color-scheme from this key.
  dconf.settings."org/gnome/desktop/interface" = {
    color-scheme = "prefer-dark";
    gtk-theme = "adw-gtk3-dark";
  };

  # Nemo's right-click menu: hide "Pin File"/"Unpin File" and "Add to/Remove from favorites". Only these
  # keys are set, so the other entries hidden by hand (copy, cut, scripts) stay as they are.
  dconf.settings."org/nemo/preferences/menu-config" = {
    selection-menu-pin = false;
    selection-menu-favorite = false;
  };

  # docker-API clients talk to the user's Podman socket (virtualisation.podman in common.nix)
  home.sessionVariables.DOCKER_HOST = "unix://$XDG_RUNTIME_DIR/podman/podman.sock";

  home.pointerCursor = {
    enable = true;
    name = "Bibata-Modern-Classic";
    package = pkgs.bibata-cursors;
    size = 24;
  };

  home.packages = with pkgs; [
    t3code-latest # T3 Code `t3` CLI/server, from GitHub (pkgs/t3code.nix)
    # hyprland ecosystem
    hyprlock
    hyprshutdown
    awww
    quickshell # wrapped with QtMultimedia, see the let block
    ffmpeg-headless # quickshell-wallpaper/scripts/prepare-video.sh
    mpvpaper # quickshell-wallpaper's raw video mode: NVDEC straight to the GPU (~4% CPU at 4K vs ~13-23% through Qt)
    hyprpicker
    xsettingsd
    xdg-terminal-exec
    matugen
    adw-gtk3
    adwaita-icon-theme # the icon theme quickshell and gtk use

    # runtime for the knowledge vault's Claude hooks and qmd MCP server (.claude/scripts/*.ts)
    nodejs

    # the voice assistant's agents are tabs of one herdr session (~/git/voice-assistant, mcp_voice.py start_agent)
    herdr

    # menus, clipboard, screenshots
    grimblast
    slurp # region picker of the screen-share menu (quickshell/Share.qml)
    cliphist
    wl-clipboard
    imagemagick
    librsvg
    # rofimoji's module provides the emoji data for quickshell/scripts/emoji.py; numpy is for
    # cat/voice.py (the kitty cats singing along)
    (python3.withPackages (ps: [ ps.pyvips ps.numpy (ps.toPythonModule rofimoji) ]))

    # quickshell bar and menus
    jq
    ddcutil
    # nemo with the Mint default extensions (nemo-fileroller = Compress/Extract in the context menu,
    # nemo-python); Space previews images in imv (nemo/media.nix). nemo-preview is left out: it
    # segfaults on Wayland.
    nemo-with-extensions
    _7zz # file-roller shells out to 7zz for .7z and password-protected archives
    imv
    dux-calendar
    pavucontrol
    iwgtk
    playerctl
    pulseaudio # pactl: cat/voice.py watches playback with it (the sound server is pipewire-pulse)
    brightnessctl
    goose # goosectl, the sidebar's goose toggle (flake.nix)

    # terminal
    kitty
    starship
    fastfetch
    btop
    eza
    zoxide
    fzf
    unzip
    zip
    file
    lsof

    # Standalone apps and toys (anki, mousepad, vscode, signal-desktop, transmission_4-gtk,
    # obsidian, vlc, mpv, fortune, cowsay, lolcat) are installed with `nix profile install`,
    # not declared here.
  ];
}
