{ config, lib, pkgs, ... }:

# Nemo's right-click groups for media files: Quick Convert, Quick Edit, Encryption and View Metadata.
# nemo-media.py does the work. This file generates one .nemo_action per menu entry (its Extensions
# line makes Nemo show the entry only for fitting files) and the actions-tree.json that nests them.
let
  # Shared with the script (substituted into it), so menus and code agree on what a file is
  kinds = {
    image = [ "png" "jpg" "jpeg" "webp" "avif" "heic" "jxl" "bmp" "tiff" "tif" ];
    svg = [ "svg" ];
    gif = [ "gif" ];
    video = [ "mp4" "mkv" "webm" "mov" "avi" ];
    audio = [ "mp3" "flac" "wav" "ogg" "opus" "m4a" "aac" ];
  };
  of = names: lib.concatMap (k: kinds.${k}) names;

  tools = with pkgs; [ ffmpeg imagemagick librsvg gifsicle exiftool libnotify gnupg coreutils ];
  nemo-media = pkgs.stdenv.mkDerivation {
    pname = "nemo-media";
    version = "1";
    src = ./nemo-media.py;
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.wrapGAppsHook3 pkgs.gobject-introspection ];
    buildInputs = [ pkgs.gtk3 ];
    installPhase = ''
      install -Dm755 $src $out/bin/nemo-media
      substituteInPlace $out/bin/nemo-media \
        --replace-fail "@python@" ${pkgs.python3.withPackages (ps: [ ps.pygobject3 ])}/bin/python3 \
        --replace-fail "@kinds@" ${lib.escapeShellArg (builtins.toJSON kinds)} \
        --replace-fail "@targets@" ${lib.escapeShellArg (builtins.toJSON targets)}
    '';
    preFixup = ''
      gappsWrapperArgs+=(--prefix PATH : ${lib.makeBinPath tools})
    '';
    meta.mainProgram = "nemo-media";
  };
  exe = lib.getExe nemo-media;

  # Quick Convert: target format -> which kinds can become it. A file already in the target format
  # does not get the entry. The script picks the conversion from the source's kind.
  img = { icon = "image-x-generic"; };
  vid = { icon = "video-x-generic"; };
  aud = { icon = "audio-x-generic"; };
  convertTargets = {
    png = img // { from = [ "image" "svg" "gif" ]; };
    jpg = img // { from = [ "image" "svg" "gif" ]; same = [ "jpg" "jpeg" ]; };
    webp = img // { from = [ "image" "svg" "gif" ]; };
    avif = img // { from = [ "image" "gif" ]; };
    jxl = img // { from = [ "image" "gif" ]; };
    gif = img // { from = [ "image" "video" ]; };
    mp4 = vid // { from = [ "video" "gif" ]; };
    webm = vid // { from = [ "video" "gif" ]; };
    mkv = vid // { from = [ "video" "gif" ]; };
    mp3 = aud // { from = [ "audio" ]; };
    opus = aud // { from = [ "audio" ]; };
    flac = aud // { from = [ "audio" ]; };
    wav = aud // { from = [ "audio" ]; };
    ogg = aud // { from = [ "audio" ]; };
    m4a = aud // { from = [ "audio" ]; };
  };
  extractTargets = [ "mp3" "opus" "flac" "wav" ];
  # For the Convert… dialog: every target with the kinds that can become it (video via audio extraction)
  targets = lib.mapAttrs (fmt: t: t.from ++ lib.optional (lib.elem fmt extractTargets) "video") convertTargets;
  upper = lib.toUpper;
  label = fmt: if fmt == "webp" then "WebP" else upper fmt;

  actions =
    lib.mapAttrs' (fmt: t: lib.nameValuePair "convert-to-${fmt}" {
      name = "Convert to ${label fmt}";
      comment = "Convert the selection to ${label fmt} next to the originals";
      args = "convert ${fmt}";
      inherit (t) icon;
      exts = lib.subtractLists (t.same or [ fmt ]) (of t.from);
    }) convertTargets
    // lib.listToAttrs (map (fmt: lib.nameValuePair "extract-${fmt}" {
      name = "Extract audio as ${label fmt}";
      comment = "Save the audio track as ${label fmt} next to the video";
      args = "convert ${fmt}";
      icon = "audio-x-generic";
      exts = kinds.video;
    }) extractTargets)
    // {
      edit-convert = {
        name = "Convert…";
        comment = "Convert to another format with quality settings";
        args = "convertto";
        icon = "emblem-synchronizing";
        exts = of [ "image" "svg" "gif" "video" "audio" ];
      };
      edit-resize = {
        name = "Resize…";
        comment = "Resize the selection to a new size (SVG stays vector)";
        args = "resize";
        icon = "zoom-fit-best";
        exts = of [ "image" "svg" "gif" "video" ];
      };
      edit-speed = {
        name = "Speed / Duration…";
        comment = "Change speed or duration, optionally trimming";
        args = "speed";
        icon = "media-seek-forward";
        exts = of [ "gif" "video" "audio" ];
      };
      edit-compress = {
        name = "Compress…";
        comment = "Make the selection smaller";
        args = "compress";
        icon = "package-x-generic";
        exts = lib.subtractLists [ "bmp" "flac" "wav" ] (of [ "image" "gif" "video" "audio" ]);
      };
      edit-strip = {
        name = "Strip Metadata";
        comment = "Save a copy without metadata (EXIF, tags, comments)";
        args = "strip";
        icon = "edit-clear";
        exts = of (lib.attrNames kinds);
      };
      preview = {
        name = "Preview";
        comment = "Open the selected images big in imv";
        exec = "${lib.getExe pkgs.imv} %F";
        icon = "image-x-generic";
        exts = of [ "image" "svg" "gif" ];
      };
      encrypt = {
        name = "Encrypt…";
        comment = "Encrypt the selection with a passphrase (gpg, AES-256, no compression)";
        args = "encrypt";
        icon = "changes-prevent-symbolic";
        exts = [ "nodirs" ];
      };
      decrypt = {
        name = "Decrypt…";
        comment = "Decrypt the selected .gpg files with their passphrase";
        args = "decrypt";
        icon = "changes-allow-symbolic";
        exts = [ "gpg" ];
      };
      view-metadata = {
        name = "View Metadata";
        comment = "Show everything exiftool finds";
        args = "metadata";
        icon = "document-properties";
        exts = [ "nodirs" ];
      };
    };

  mkAction = id: a: lib.nameValuePair "nemo/actions/${id}.nemo_action" {
    text = ''
      [Nemo Action]
      Name=${a.name}
      Comment=${a.comment}
      Exec=${a.exec or "${exe} ${a.args} %F"}
      Icon-Name=${a.icon}
      Selection=notnone
      Extensions=${lib.concatMapStrings (e: "${e};") a.exts}
    '';
  };

  # actions-tree.json: an action's uuid is its file name
  leaf = id: user-label: { uuid = "${id}.nemo_action"; type = "action"; inherit user-label; };
  sep = n: { uuid = "separator-${toString n}"; type = "separator"; };
  convertLeaf = fmt: leaf "convert-to-${fmt}" (label fmt);
  tree.toplevel = [
    (leaf "preview" "Preview" // { accelerator = "space"; })
    {
      uuid = "quick-convert";
      type = "submenu";
      user-label = "Quick Convert";
      user-icon = "emblem-synchronizing";
      children =
        map convertLeaf [ "png" "jpg" "webp" "avif" "jxl" "gif" ]
        ++ [ (sep 1) ]
        ++ map convertLeaf [ "mp4" "webm" "mkv" ]
        ++ [ (sep 2) ]
        ++ map convertLeaf [ "mp3" "opus" "flac" "wav" "ogg" "m4a" ]
        ++ [ (sep 3) ]
        ++ map (fmt: leaf "extract-${fmt}" "Extract audio: ${label fmt}") extractTargets;
    }
    {
      uuid = "quick-edit";
      type = "submenu";
      user-label = "Quick Edit";
      user-icon = "document-edit";
      children = [
        (leaf "edit-convert" "Convert…")
        (leaf "edit-resize" "Resize…")
        (leaf "edit-speed" "Speed / Duration…")
        (leaf "edit-compress" "Compress…")
        (leaf "edit-strip" "Strip Metadata")
      ];
    }
    {
      uuid = "encryption";
      type = "submenu";
      user-label = "Encryption";
      user-icon = "changes-prevent-symbolic";
      children = [
        (leaf "encrypt" "Encrypt…")
        (leaf "decrypt" "Decrypt…")
      ];
    }
    (leaf "view-metadata" "View Metadata")
  ];
in
{
  home.packages = [ nemo-media ];
  xdg.dataFile = lib.mapAttrs' mkAction actions;
  xdg.configFile."nemo/actions-tree.json".text = builtins.toJSON tree;
}
