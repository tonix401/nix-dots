#!@python@
"""Media actions for Nemo: convert, resize, speed, compress, strip, view metadata, encrypt and decrypt.

The .nemo_action files that media.nix generates call
    nemo-media [--params JSON] <op> [fmt] FILES...
Without --params an op that needs input opens a GTK dialog first. --params supplies the dialog's
values and skips every window (used for testing, results are printed).
"""
import json
import re
import subprocess
import sys
import threading
from pathlib import Path

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango  # noqa: E402

# A fixed program name makes it the window class, so Hyprland can match these windows
GLib.set_prgname("nemo-media")

# kind name -> extensions, substituted from media.nix so the menus and this script agree
KINDS = json.loads('@kinds@')
# target format -> kinds that can become it
TARGETS = json.loads('@targets@')
FFMPEG = ["ffmpeg", "-n", "-hide_banner", "-loglevel", "error"]


class Cancelled(Exception):
    pass


def kind_of(path):
    ext = path.suffix.lower().lstrip(".")
    return next((k for k, exts in KINDS.items() if ext in exts), None)


def out_path(src, suffix, ext=None):
    """name<suffix>.<ext> next to the source; never an existing file (adds -2, -3, ...)."""
    ext = ext or src.suffix.lstrip(".")
    cand = src.with_name(f"{src.stem}{suffix}.{ext}")
    n = 2
    while cand.exists():
        cand = src.with_name(f"{src.stem}{suffix}-{n}.{ext}")
        n += 1
    return cand


# ---- running tools ----------------------------------------------------------------------------

cancel = threading.Event()
current = None


def run(cmd, data=None):
    """Run a tool, return its stdout bytes. Raises RuntimeError with the last stderr line."""
    global current
    if cancel.is_set():
        raise Cancelled
    current = subprocess.Popen(
        [str(c) for c in cmd],
        stdin=subprocess.PIPE if data is not None else subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    out, err = current.communicate(data)
    if cancel.is_set():
        raise Cancelled
    if current.returncode != 0:
        lines = [l for l in err.decode(errors="replace").splitlines() if l.strip()]
        raise RuntimeError(lines[-1] if lines else f"{cmd[0]} failed ({current.returncode})")
    return out


def make(out, cmd, data=None):
    """Run cmd, which writes `out`; remove a partial file on failure or cancel."""
    try:
        run(cmd, data)
    except BaseException:
        out.unlink(missing_ok=True)
        raise
    return out


def probe(path, entries, select=None):
    cmd = ["ffprobe", "-v", "error"]
    if select:
        cmd += ["-select_streams", select]
    cmd += ["-show_entries", entries, "-of", "csv=p=0:s=x", path]
    return run(cmd).decode().strip()


def duration(path):
    try:
        return float(probe(path, "format=duration"))
    except ValueError:
        return 0.0


def has_audio(path):
    return bool(probe(path, "stream=index", "a"))


def size_of(path):
    """(width, height) of an image, gif, video or svg."""
    if kind_of(path) == "svg":
        w, h, _ = svg_size(path.read_text(errors="replace"))
        return round(w), round(h)
    w, h = probe(path, "stream=width,height", "v:0").splitlines()[0].split("x")
    return int(w), int(h)


# ---- svg --------------------------------------------------------------------------------------

SVG_TAG = re.compile(r"<svg\b[^>]*>", re.S)


def svg_attr(tag, name):
    m = re.search(r'(?<![\w:-])' + name + r'\s*=\s*"([^"]*)"', tag)
    return m.group(1) if m else None


def number(text):
    m = re.match(r"\s*([\d.]+)", text or "")
    return float(m.group(1)) if m and "%" not in text else None


def svg_size(text):
    """(width, height, root tag) from width/height, else from the viewBox."""
    m = SVG_TAG.search(text)
    if not m:
        raise RuntimeError("not an SVG file")
    tag = m.group(0)
    w, h = number(svg_attr(tag, "width")), number(svg_attr(tag, "height"))
    vb = svg_attr(tag, "viewBox")
    if vb and (w is None or h is None):
        parts = re.split(r"[\s,]+", vb.strip())
        w, h = float(parts[2]), float(parts[3])
    if not w or not h:
        raise RuntimeError("SVG has no size or viewBox")
    return w, h, tag


def set_attr(tag, name, value):
    pat = re.compile(r'(?<![\w:-])' + name + r'\s*=\s*"[^"]*"')
    if pat.search(tag):
        return pat.sub(f'{name}="{value}"', tag, count=1)
    return tag[:-2] + f' {name}="{value}"/>' if tag.endswith("/>") else tag[:-1] + f' {name}="{value}">'


def new_size(w, h, p):
    mode = p["mode"]
    if mode == "percent":
        return w * p["percent"] / 100, h * p["percent"] / 100
    if mode == "width":
        return p["width"], h * p["width"] / w
    if mode == "height":
        return w * p["height"] / h, p["height"]
    return p["width"], p["height"]


def svg_resize(src, p):
    """Rewrite the root tag only: new width/height, and a viewBox so the drawing scales."""
    text = src.read_text(errors="replace")
    w, h, tag = svg_size(text)
    nw, nh = new_size(w, h, p)
    new = tag
    if svg_attr(tag, "viewBox") is None:
        new = set_attr(new, "viewBox", f"0 0 {w:g} {h:g}")
    new = set_attr(set_attr(new, "width", f"{nw:g}"), "height", f"{nh:g}")
    out = out_path(src, "-resized")
    out.write_text(text.replace(tag, new, 1))
    return out


def svg_strip(src):
    text = src.read_text(errors="replace")
    for pat in (r"<metadata\b.*?</metadata>", r"<title\b.*?</title>", r"<desc\b.*?</desc>",
                r"<!--.*?-->", r"<\?xpacket.*?\?>"):
        text = re.sub(pat, "", text, flags=re.S)
    out = out_path(src, "-clean")
    out.write_text(text)
    return out


# ---- codecs -----------------------------------------------------------------------------------

AUDIO_CODEC = {
    "mp3": ["-c:a", "libmp3lame"], "opus": ["-c:a", "libopus"], "ogg": ["-c:a", "libvorbis"],
    "m4a": ["-c:a", "aac"], "aac": ["-c:a", "aac"], "flac": ["-c:a", "flac"], "wav": ["-c:a", "pcm_s16le"],
}
AUDIO_DEFAULT_RATE = {"mp3": "192k", "opus": "128k", "ogg": "160k", "m4a": "192k", "aac": "192k"}


def acodec(ext, bitrate=None):
    args = list(AUDIO_CODEC[ext])
    rate = (bitrate or AUDIO_DEFAULT_RATE.get(ext)) if ext in AUDIO_DEFAULT_RATE else None
    return args + ["-b:a", rate] if rate else args


def vcodec(ext, crf):
    """x264 for most containers; webm gets VP9, whose CRF scale runs about 10 higher."""
    if ext == "webm":
        return ["-c:v", "libvpx-vp9", "-crf", str(min(crf + 10, 63)), "-b:v", "0", "-row-mt", "1",
                "-pix_fmt", "yuv420p"]
    return ["-c:v", "libx264", "-crf", str(crf), "-preset", "medium", "-pix_fmt", "yuv420p"]


def video_audio(ext):
    return ["-c:a", "libopus", "-b:a", "128k"] if ext == "webm" else ["-c:a", "aac", "-b:a", "160k"]


def atempo(factor):
    parts = []
    while factor > 2:
        parts.append(2.0)
        factor /= 2
    while factor < 0.5:
        parts.append(0.5)
        factor *= 2
    parts.append(factor)
    return ",".join(f"atempo={x:.4f}" for x in parts)


PALETTE = "split[a][b];[a]palettegen[p];[b][p]paletteuse"
EVEN = "scale=trunc(iw/2)*2:trunc(ih/2)*2"


# ---- operations: each returns the file it wrote ------------------------------------------------

DEFAULT_QUALITY = {"jpg": 92, "webp": 90, "avif": 60, "jxl": 90}


def image_args(fmt, p):
    """magick options for the target: JPG flattens transparency; WebP and JXL can be lossless."""
    if fmt in ("jpg", "jpeg"):
        return ["-background", "white", "-alpha", "remove", "-alpha", "off",
                "-quality", p.get("quality", 92)]
    if fmt == "webp" and p.get("lossless"):
        # lossless alone still dithers about 0.2 % of the pixels; exact makes it bit-for-bit
        return ["-define", "webp:lossless=true", "-define", "webp:exact=true"]
    if fmt == "jxl" and p.get("lossless"):
        return ["-quality", 100]
    if fmt in DEFAULT_QUALITY:
        return ["-quality", p.get("quality", DEFAULT_QUALITY[fmt])]
    return []


def convert(src, p):
    fmt, k = p["fmt"], kind_of(src)
    out = out_path(src, "", fmt)
    if k == "svg":
        png = run(["rsvg-convert", "-z", p.get("scale", 2), "-f", "png", src])
        if fmt == "png":
            out.write_bytes(png)
            return out
        return make(out, ["magick", "png:-", *image_args(fmt, p), out], png)
    if k in ("image", "gif") and fmt in KINDS["image"] + ["gif"]:
        first = f"{src}[0]" if k == "gif" and fmt != "webp" else src
        return make(out, ["magick", first, *image_args(fmt, p), out])
    if fmt in KINDS["audio"]:
        rate = f"{p['bitrate']}k" if p.get("bitrate") else None
        return make(out, [*FFMPEG, "-i", src, "-vn", *acodec(fmt, rate), out])
    if fmt == "gif":
        scale = f"scale='min({p.get('gif_width', 640)},iw)':-1:flags=lanczos"
        return make(out, [*FFMPEG, "-i", src, "-vf", f"fps={p.get('fps', 15)},{scale},{PALETTE}",
                          "-loop", "0", out])
    if fmt in KINDS["video"]:
        vf = EVEN if k == "gif" else "null"
        return make(out, [*FFMPEG, "-i", src, "-map", "0:v:0", "-map", "0:a?", "-vf", vf,
                          *vcodec(fmt, p.get("crf", 20)), *video_audio(fmt), out])
    raise RuntimeError(f"cannot convert {src.suffix} to {fmt}")


def resize(src, p):
    p = {"percent": 100, "width": 1, "height": 1, **p}
    k = kind_of(src)
    if k == "svg":
        return svg_resize(src, p)
    out = out_path(src, "-resized")
    mode = p["mode"]
    if k == "image":
        geo = {"percent": f"{p['percent']}%", "width": f"{p['width']}x", "height": f"x{p['height']}",
               "exact": f"{p['width']}x{p['height']}!"}[mode]
        return make(out, ["magick", src, "-resize", geo, out])
    if k == "gif":
        flag = {"percent": ["--scale", p["percent"] / 100], "width": ["--resize-width", p["width"]],
                "height": ["--resize-height", p["height"]],
                "exact": ["--resize", f"{p['width']}x{p['height']}"]}[mode]
        return make(out, ["gifsicle", "-O3", *flag, src, "-o", out])
    ext = src.suffix.lstrip(".").lower()
    vf = {"percent": f"scale=trunc(iw*{p['percent']}/200)*2:trunc(ih*{p['percent']}/200)*2",
          "width": f"scale={p['width'] // 2 * 2}:-2", "height": f"scale=-2:{p['height'] // 2 * 2}",
          "exact": f"scale={p['width'] // 2 * 2}:{p['height'] // 2 * 2}"}[mode]
    return make(out, [*FFMPEG, "-i", src, "-vf", vf, "-map", "0:v:0", "-map", "0:a?", *vcodec(ext, 20),
                      "-c:a", "copy", out])


def speed(src, p):
    k, ext = kind_of(src), src.suffix.lstrip(".").lower()
    start, end = p.get("start", 0) or 0, p.get("end", 0) or 0
    length = (end or duration(src)) - start
    factor = p["speed"] if p["mode"] == "speed" else length / p["duration"]
    out = out_path(src, "-speed")
    trim = (["-ss", start] if start else []) + (["-to", end] if end else [])
    base = [*FFMPEG, *trim, "-i", src]
    if k == "audio":
        return make(out, [*base, "-vn", "-af", atempo(factor), *acodec(ext), out])
    vf = f"setpts=PTS/{factor:.6f}"
    if k == "gif":
        return make(out, [*base, "-vf", f"{vf},{PALETTE}", "-loop", "0", out])
    if has_audio(src):
        return make(out, [*base, "-vf", vf, "-af", atempo(factor), *vcodec(ext, 20), *video_audio(ext), out])
    return make(out, [*base, "-vf", vf, "-an", *vcodec(ext, 20), out])


def compress(src, p):
    k, ext = kind_of(src), src.suffix.lstrip(".").lower()
    out = out_path(src, "-compressed")
    if k == "image":
        if ext == "png":
            extra = ["-define", "png:compression-level=9"] + (["-colors", "256"] if p.get("png_colors") else [])
        elif ext in ("tif", "tiff"):
            extra = ["-compress", "zip"]
        else:
            extra = ["-quality", p["quality"]]
        return make(out, ["magick", src, *extra, out])
    if k == "gif":
        return make(out, ["gifsicle", "-O3", f"--lossy={p['lossy']}", "--colors", p["colors"], src, "-o", out])
    if k == "audio":
        return make(out, [*FFMPEG, "-i", src, "-vn", *acodec(ext, f"{p['bitrate']}k"), out])
    vf = ["-vf", f"scale=-2:'min({p['max_height']},ih)'"] if p.get("max_height") else []
    return make(out, [*FFMPEG, "-i", src, *vf, "-map", "0:v:0", "-map", "0:a?", *vcodec(ext, p["crf"]),
                      *video_audio(ext), out])


def strip(src, p):
    k = kind_of(src)
    if k == "svg":
        return svg_strip(src)
    out = out_path(src, "-clean")
    if k in ("video", "audio"):
        return make(out, [*FFMPEG, "-i", src, "-map", "0", "-map_metadata", "-1", "-map_chapters", "-1",
                          "-c", "copy", "-fflags", "+bitexact", out])
    out.write_bytes(src.read_bytes())
    try:
        run(["exiftool", "-all=", "-overwrite_original", out])
    except RuntimeError:
        out.unlink(missing_ok=True)
        make(out, ["magick", src, "-strip", out])
    return out


def gpg_out(src, name):
    """`name` next to src; never an existing file (adds -2, -3, ... before the extension)."""
    cand = src.with_name(name)
    n = 2
    while cand.exists():
        cand = src.with_name(f"{Path(name).stem}-{n}{Path(name).suffix}")
        n += 1
    return cand


def encrypt(src, p):
    out = gpg_out(src, f"{src.name}.gpg")
    make(out, ["gpg", "--batch", "--yes", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
               "--symmetric", "--cipher-algo", "AES256", "--compress-algo", "none", "-o", out, src],
         p["passphrase"].encode())
    if not p["keep"]:
        run(["shred", "--remove", src])
    return out


def decrypt(src, p):
    name = src.name[:-4] if src.suffix.lower() == ".gpg" and len(src.name) > 4 else f"{src.name}.decrypted"
    out = gpg_out(src, name)
    make(out, ["gpg", "--batch", "--yes", "--pinentry-mode", "loopback", "--passphrase-fd", "0",
               "--decrypt", "-o", out, src], p["passphrase"].encode())
    if not p["keep"]:
        run(["shred", "--remove", src])
    return out


# ---- dialogs -----------------------------------------------------------------------------------

class Form(Gtk.Dialog):
    def __init__(self, title):
        super().__init__(title=title)
        self.set_resizable(False)
        self.add_button("Cancel", Gtk.ResponseType.CANCEL)
        self.add_button("Apply", Gtk.ResponseType.OK)
        self.set_default_response(Gtk.ResponseType.OK)
        # GTK pads the content and button areas differently; zero that and use one 18 px margin
        self.get_content_area().set_border_width(0)
        buttons = self.get_action_area()
        buttons.set_border_width(0)
        buttons.set_margin_start(18)
        buttons.set_margin_end(18)
        buttons.set_margin_bottom(18)
        self.grid = Gtk.Grid(column_spacing=12, row_spacing=10, margin=18, margin_bottom=14)
        self.get_content_area().add(self.grid)
        self.rows = 0
        self.on_show = None  # called after show_all, to hide the rows that do not apply

    def row(self, label, widget):
        lab = Gtk.Label(label=label, xalign=0)
        self.grid.attach(lab, 0, self.rows, 1, 1)
        self.grid.attach(widget, 1, self.rows, 1, 1)
        self.rows += 1
        widget.set_hexpand(True)
        widget.row_label = lab
        return lab

    def toggle(self, widget, visible):
        widget.set_visible(visible)
        if getattr(widget, "row_label", None):
            widget.row_label.set_visible(visible)

    def note(self, text):
        lab = Gtk.Label(label=text, xalign=0, wrap=True, max_width_chars=44)
        lab.get_style_context().add_class("dim-label")
        self.grid.attach(lab, 0, self.rows, 2, 1)
        self.rows += 1

    def heading(self, text):
        lab = Gtk.Label(xalign=0, margin_top=6)
        lab.set_markup(f"<b>{GLib.markup_escape_text(text)}</b>")
        self.grid.attach(lab, 0, self.rows, 2, 1)
        self.rows += 1

    def spin(self, label, value, lo, hi, step=1, digits=0):
        sp = Gtk.SpinButton.new_with_range(lo, hi, step)
        sp.set_digits(digits)
        sp.set_value(value)
        sp.set_activates_default(True)
        self.row(label, sp)
        return sp

    def combo(self, label, options, active=0):
        cb = Gtk.ComboBoxText()
        for o in options:
            cb.append_text(o)
        cb.set_active(active)
        self.row(label, cb)
        return cb

    def check(self, label, active=False):
        cb = Gtk.CheckButton(label=label, active=active)
        self.grid.attach(cb, 0, self.rows, 2, 1)
        self.rows += 1
        return cb

    def slider(self, label, value, lo, hi):
        sc = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, lo, hi, 1)
        sc.set_digits(0)
        sc.set_value(value)
        sc.set_value_pos(Gtk.PositionType.RIGHT)
        sc.set_size_request(220, -1)
        self.row(label, sc)
        return sc

    def ask(self):
        self.show_all()
        if self.on_show:
            self.on_show()
        return self.run() == Gtk.ResponseType.OK


def title_for(what, files):
    return f"{what} {files[0].name}" if len(files) == 1 else f"{what} {len(files)} files"


FORMAT_ORDER = ["png", "jpg", "webp", "avif", "jxl", "gif", "mp4", "webm", "mkv",
                "mp3", "opus", "flac", "wav", "ogg", "m4a"]
BITRATES = ["96", "128", "160", "192", "256", "320"]
DEFAULT_BITRATE = {"mp3": "192", "opus": "128", "ogg": "160", "m4a": "192"}


def format_label(fmt):
    return "WebP" if fmt == "webp" else fmt.upper()


def ask_convertto(files, _):
    """Pick a target format, then only the quality settings that format has."""
    kinds = {kind_of(f) for f in files}
    have = {f.suffix.lower().lstrip(".").replace("jpeg", "jpg") for f in files}
    fmts = [f for f in FORMAT_ORDER if f in TARGETS and f not in have and all(k in TARGETS[f] for k in kinds)]
    if not fmts:
        notify("Convert", "No common target format for this selection", True)
        return None
    form = Form(title_for("Convert", files))
    fmt = form.combo("Convert to", [format_label(f) for f in fmts])
    scale = form.spin("SVG scale (×)", 2, 0.1, 32, 0.5, 1)
    quality = form.slider("Quality", 90, 1, 100)
    lossless = form.check("Lossless", False)
    crf = form.slider("Quality loss (CRF, higher = smaller)", 20, 14, 40)
    bitrate = form.combo("Bitrate (kbit/s)", BITRATES, BITRATES.index("192"))
    fps = form.spin("Frames per second", 15, 1, 60)
    width = form.spin("Width (px, max)", 640, 16, 4096)

    def current():
        return fmts[fmt.get_active()]

    def update(_=None):
        f = current()
        form.toggle(scale, "svg" in kinds)
        form.toggle(quality, f in DEFAULT_QUALITY)
        form.toggle(lossless, f in ("webp", "jxl"))
        quality.set_sensitive(not lossless.get_active())
        form.toggle(crf, f in ("mp4", "webm", "mkv"))
        form.toggle(bitrate, f in DEFAULT_BITRATE)
        form.toggle(fps, f == "gif" and "video" in kinds)
        form.toggle(width, f == "gif" and "video" in kinds)
        form.resize(1, 1)

    def on_format(_):
        f = current()
        if f in DEFAULT_QUALITY:
            quality.set_value(DEFAULT_QUALITY[f])
        if f in DEFAULT_BITRATE:
            bitrate.set_active(BITRATES.index(DEFAULT_BITRATE[f]))
        update()

    fmt.connect("changed", on_format)
    lossless.connect("toggled", update)
    on_format(None)
    form.on_show = update
    if not form.ask():
        return None
    f = current()
    return {"fmt": f, "scale": scale.get_value(), "quality": int(quality.get_value()),
            "lossless": lossless.get_active(), "crf": int(crf.get_value()),
            "bitrate": bitrate.get_active_text(), "fps": int(fps.get_value()),
            "gif_width": int(width.get_value())}


def ask_resize(files, _):
    form = Form(title_for("Resize", files))
    mode = form.combo("Mode", ["Percent", "Width, keep ratio", "Height, keep ratio", "Exact size"])
    try:
        w0, h0 = size_of(files[0]) if len(files) == 1 else (1280, 720)
    except Exception:
        w0, h0 = 1280, 720
    pct = form.spin("Percent", 50, 1, 1000)
    wid = form.spin("Width (px)", w0, 1, 30000)
    hei = form.spin("Height (px)", h0, 1, 30000)
    lock = form.check("Keep aspect ratio", True)
    guard = [False]

    def link(src_spin, dst_spin, ratio):
        def changed(_):
            if guard[0] or not lock.get_active() or mode.get_active() != 3:
                return
            guard[0] = True
            dst_spin.set_value(max(1, round(src_spin.get_value() * ratio)))
            guard[0] = False
        return changed

    wid.connect("value-changed", link(wid, hei, h0 / w0))
    hei.connect("value-changed", link(hei, wid, w0 / h0))

    def sensitivity(_=None):
        m = mode.get_active()
        pct.set_sensitive(m == 0)
        wid.set_sensitive(m in (1, 3))
        hei.set_sensitive(m in (2, 3))
        lock.set_sensitive(m == 3)

    mode.connect("changed", sensitivity)
    sensitivity()
    if not form.ask():
        return None
    return {"mode": ["percent", "width", "height", "exact"][mode.get_active()], "percent": pct.get_value(),
            "width": int(wid.get_value()), "height": int(hei.get_value())}


def ask_speed(files, _):
    form = Form(title_for("Speed / duration of", files))
    if len(files) == 1:
        form.note(f"Length: {duration(files[0]):.1f} s")
    mode = form.combo("Set", ["Speed factor", "Target duration"])
    fac = form.spin("Speed (×)", 2, 0.1, 32, 0.25, 2)
    dur = form.spin("Duration (s)", 10, 0.1, 100000, 1, 1)
    form.heading("Trim first (optional)")
    start = form.spin("From (s)", 0, 0, 100000, 1, 1)
    end = form.spin("To (s, 0 = end)", 0, 0, 100000, 1, 1)

    def sensitivity(_=None):
        fac.set_sensitive(mode.get_active() == 0)
        dur.set_sensitive(mode.get_active() == 1)

    mode.connect("changed", sensitivity)
    sensitivity()
    if not form.ask():
        return None
    return {"mode": ["speed", "duration"][mode.get_active()], "speed": fac.get_value(),
            "duration": dur.get_value(), "start": start.get_value(), "end": end.get_value()}


def ask_compress(files, _):
    kinds = {kind_of(f) for f in files}
    form = Form(title_for("Compress", files))
    fields = {}
    if "image" in kinds:
        form.heading("Images")
        fields["quality"] = form.slider("Quality", 75, 1, 100)
        fields["png_colors"] = form.check("PNG: reduce to 256 colours (lossy)", False)
    if "video" in kinds:
        form.heading("Video")
        fields["crf"] = form.slider("CRF (higher = smaller)", 28, 18, 40)
        fields["max_height"] = form.spin("Max height (px, 0 = keep)", 0, 0, 8640)
    if "audio" in kinds:
        form.heading("Audio")
        fields["bitrate"] = form.combo("Bitrate (kbit/s)", ["64", "96", "128", "160", "192", "256"], 2)
    if "gif" in kinds:
        form.heading("GIF")
        fields["lossy"] = form.slider("Lossy level", 80, 0, 200)
        fields["colors"] = form.spin("Colours", 256, 2, 256)
    if not form.ask():
        return None
    out = {}
    for name, w in fields.items():
        if isinstance(w, Gtk.CheckButton):
            out[name] = w.get_active()
        elif isinstance(w, Gtk.ComboBoxText):
            out[name] = w.get_active_text()
        else:
            out[name] = int(w.get_value())
    return out


def passphrase_entry(form, label):
    entry = Gtk.Entry(visibility=False, activates_default=True, width_chars=28)
    form.row(label, entry)
    return entry


def ask_encrypt(files, _):
    form = Form(title_for("Encrypt", files))
    pw = passphrase_entry(form, "Passphrase")
    again = passphrase_entry(form, "Repeat")
    keep = form.check("Keep the original (off: shred it)", True)
    mismatch = Gtk.Label(xalign=0)
    mismatch.get_style_context().add_class("error")
    form.grid.attach(mismatch, 0, form.rows, 2, 1)
    while form.ask():
        if not pw.get_text():
            mismatch.set_text("Enter a passphrase")
        elif pw.get_text() != again.get_text():
            mismatch.set_text("The passphrases do not match")
        else:
            params = {"passphrase": pw.get_text(), "keep": keep.get_active()}
            form.destroy()
            return params
    form.destroy()
    return None


def ask_decrypt(files, _):
    form = Form(title_for("Decrypt", files))
    pw = passphrase_entry(form, "Passphrase")
    keep = form.check("Keep the encrypted file", True)
    if not form.ask():
        return None
    return {"passphrase": pw.get_text(), "keep": keep.get_active()}


# ---- metadata window ---------------------------------------------------------------------------

def show_metadata(files):
    win = Gtk.Window(title=title_for("Metadata of", files), default_width=760, default_height=640)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin=8)
    win.add(box)
    bar = Gtk.Box(spacing=6)
    search = Gtk.SearchEntry(placeholder_text="Filter lines", hexpand=True)
    copy = Gtk.Button(label="Copy")
    bar.pack_start(search, True, True, 0)
    bar.pack_start(copy, False, False, 0)
    box.pack_start(bar, False, False, 0)
    book = Gtk.Notebook()
    book.set_show_tabs(len(files) > 1)
    box.pack_start(book, True, True, 0)

    pages = []
    for f in files:
        try:
            text = run(["exiftool", "-a", "-G1", f]).decode(errors="replace")
        except RuntimeError as e:
            text = f"exiftool failed: {e}"
        view = Gtk.TextView(editable=False, monospace=True, left_margin=6, top_margin=6)
        view.override_font(Pango.FontDescription("monospace 10"))
        scroll = Gtk.ScrolledWindow()
        scroll.add(view)
        book.append_page(scroll, Gtk.Label(label=f.name))
        pages.append((view, text.splitlines()))

    def refill(_=None):
        needle = search.get_text().lower()
        for view, lines in pages:
            view.get_buffer().set_text("\n".join(l for l in lines if needle in l.lower()))

    def do_copy(_):
        view = pages[book.get_current_page()][0]
        buf = view.get_buffer()
        text = buf.get_text(buf.get_start_iter(), buf.get_end_iter(), False)
        Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD).set_text(text, -1)

    search.connect("search-changed", refill)
    copy.connect("clicked", do_copy)
    refill()
    win.connect("destroy", Gtk.main_quit)
    win.show_all()
    Gtk.main()


# ---- driver ------------------------------------------------------------------------------------

def notify(title, body, error=False):
    subprocess.run(["notify-send", "-a", "Nemo", "-i", "dialog-error" if error else "emblem-ok-symbolic",
                    title, body], check=False)


def summary(done, errors):
    body = "\n".join([f"Created {p.name}" for p in done] + errors)
    return body


def run_headless(files, fn, params):
    for f in files:
        try:
            print(f"ok {fn(f, params)}")
        except Exception as e:
            print(f"FAIL {f.name}: {e}")


def run_with_window(files, fn, params, label):
    done, errors = [], []
    win = Gtk.Window(title=label, default_width=360, resizable=False, deletable=False)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin=16)
    win.add(box)
    text = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.MIDDLE)
    bar = Gtk.ProgressBar()
    stop = Gtk.Button(label="Cancel")
    for w in (text, bar, stop):
        box.pack_start(w, False, False, 0)
    finished = [False]

    def show():
        if not finished[0]:
            win.show_all()
        return False

    def pulse():
        bar.pulse()
        return not finished[0]

    def on_cancel(_):
        cancel.set()
        if current and current.poll() is None:
            current.terminate()

    stop.connect("clicked", on_cancel)

    def finish():
        finished[0] = True
        win.destroy()
        if cancel.is_set():
            notify(label, "Cancelled", True)
        elif errors:
            notify(f"{label}: failed", summary(done, errors), True)
        else:
            notify(label, summary(done, errors))
        Gtk.main_quit()

    def work():
        for i, f in enumerate(files, 1):
            GLib.idle_add(text.set_text, f"{i}/{len(files)}  {f.name}")
            try:
                done.append(fn(f, params))
            except Cancelled:
                break
            except Exception as e:
                errors.append(f"{f.name}: {e}")
        GLib.idle_add(finish)

    GLib.timeout_add(700, show)
    GLib.timeout_add(120, pulse)
    threading.Thread(target=work, daemon=True).start()
    Gtk.main()


OPS = {
    "convert": (convert, None, "Convert"),
    "convertto": (convert, ask_convertto, "Convert"),
    "resize": (resize, ask_resize, "Resize"),
    "speed": (speed, ask_speed, "Speed / duration"),
    "compress": (compress, ask_compress, "Compress"),
    "strip": (strip, None, "Strip metadata"),
    "encrypt": (encrypt, ask_encrypt, "Encrypt"),
    "decrypt": (decrypt, ask_decrypt, "Decrypt"),
}


def main(args):
    params = None
    if args and args[0] == "--params":
        params, args = json.loads(args[1]), args[2:]
    op, args = args[0], args[1:]
    fmt = args.pop(0) if op == "convert" else None
    files = [Path(a) for a in args]
    if op == "metadata":
        return show_metadata(files)
    fn, ask, label = OPS[op]
    if params is None:
        # Quick Convert (op "convert") never asks: convert() uses its default settings
        params = {"fmt": fmt} if op == "convert" else ask(files, None) if ask else {}
        if params is None:
            return
        run_with_window(files, fn, params, label)
    else:
        if fmt:
            params = {"fmt": fmt, **params}
        run_headless(files, fn, params)


if __name__ == "__main__":
    main(sys.argv[1:])
