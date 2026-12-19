#!/usr/bin/env python3
"""
HyDE x Lucid Hybrid Color Bridge & Wallbash Engine.

Reads HyDE curated themes (~/.config/hyde/themes/<Theme>/) and/or extracts
dynamic Wallbash palettes from the active wallpaper via ImageMagick (`magick`),
then synthesizes a WCAG-verified Material 3 palette and atomically writes:
  1. ~/.cache/quickshell/matugen.json    (all 36 Lucid Quickshell M3 keys)
  2. ~/.cache/current_theme              (active theme identifier for Quickshell)
  3. ~/.config/rofi/theme.rasi           (Rofi visual picker palette)
  4. ~/.config/hypr/hyde-theme-active.lua (Hyprland 0.57.2 Lua theme table)
  5. ~/.config/gtk-3.0/colors.css        (Lucid GTK3 @define-color tokens)
  6. ~/.config/gtk-4.0/colors.css        (Lucid GTK4 @define-color tokens)
  7. ~/.config/qt6ct/colors/lucid.conf   (Lucid Qt6ct QPalette color scheme)

Strict policy: preserves user pointer, typography, and display-manager settings
untouched. Only updates color palettes, color-scheme, and verified GTK/icon themes.
"""

from __future__ import annotations

import argparse
import colorsys
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


# ---------------------------------------------------------------------------
# Color math (exact CIELAB L* / WCAG 2.1 parity with Lucid Theme.qml)
# ---------------------------------------------------------------------------

RGB = tuple[int, int, int]


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _srgb_to_lin(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _lin_to_srgb(c: float) -> float:
    v = c * 12.92 if c <= 0.0031308 else 1.055 * (c ** (1.0 / 2.4)) - 0.055
    return clamp(v, 0.0, 1.0)


def hex_to_rgb(value: str) -> RGB:
    s = value.strip().lstrip("#")
    if len(s) == 8:
        s = s[:6]
    if len(s) == 3:
        s = "".join(ch * 2 for ch in s)
    if len(s) != 6:
        raise ValueError(f"Invalid hex color: {value!r}")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))


def rgb_to_hex(rgb: RGB) -> str:
    r, g, b = (int(clamp(round(v), 0, 255)) for v in rgb)
    return f"#{r:02x}{g:02x}{b:02x}"


def rgb_to_hex_stripped(rgb: RGB) -> str:
    return rgb_to_hex(rgb)[1:]


def rgb_to_rgba_css(rgb: RGB, alpha: float) -> str:
    r, g, b = (int(clamp(round(v), 0, 255)) for v in rgb)
    a = clamp(alpha, 0.0, 1.0)
    return f"rgba({r}, {g}, {b}, {a:.2f})"


def rgb_to_hex8(rgb: RGB, alpha: float) -> str:
    r, g, b = (int(clamp(round(v), 0, 255)) for v in rgb)
    a = int(clamp(round(alpha * 255), 0, 255))
    return f"#{r:02x}{g:02x}{b:02x}{a:02x}"


def rgb_to_hypr_rgba(rgb: RGB, alpha: float = 1.0) -> str:
    r, g, b = (int(clamp(round(v), 0, 255)) for v in rgb)
    a = int(clamp(round(alpha * 255), 0, 255))
    return f"rgba({r:02x}{g:02x}{b:02x}{a:02x})"


def parse_any_color(raw: str) -> RGB | None:
    """Parse #rgb, #rrggbb, #rrggbbaa, rgb(r,g,b), rgba(r,g,b,a), rgba(rrggbbaa)."""
    s = raw.strip().rstrip(";").strip()
    if not s:
        return None
    m = re.match(r"^#?([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$", s)
    if m and (s.startswith("#") or len(s) in (6, 8)):
        return hex_to_rgb("#" + m.group(1))
    m = re.match(r"^#([0-9a-fA-F]{3})$", s)
    if m:
        return hex_to_rgb("#" + m.group(1))
    # Hyprland rgba(rrggbbaa) or rgb(rrggbb)
    m = re.match(r"^rgba?\(\s*([0-9a-fA-F]{6})([0-9a-fA-F]{2})?\s*\)$", s)
    if m:
        return hex_to_rgb("#" + m.group(1))
    # CSS rgb(r, g, b) or rgba(r, g, b, a)
    m = re.match(
        r"^rgba?\(\s*(\d+(?:\.\d+)?)\s*,\s*(\d+(?:\.\d+)?)\s*,\s*(\d+(?:\.\d+)?)(?:\s*,\s*[^)]+)?\)$",
        s,
    )
    if m:
        return (
            int(clamp(round(float(m.group(1))), 0, 255)),
            int(clamp(round(float(m.group(2))), 0, 255)),
            int(clamp(round(float(m.group(3))), 0, 255)),
        )
    return None


def relative_luminance(rgb: RGB) -> float:
    r, g, b = (v / 255.0 for v in rgb)
    return 0.2126 * _srgb_to_lin(r) + 0.7152 * _srgb_to_lin(g) + 0.0722 * _srgb_to_lin(b)


def tone_of(rgb: RGB) -> float:
    """Material 3 / CIELAB L* tone in [0, 100], identical to Lucid Theme.qml."""
    y = relative_luminance(rgb)
    return y * 903.2963 if y <= 0.008856 else 116.0 * (y ** (1.0 / 3.0)) - 16.0


def _y_at_tone(t: float) -> float:
    return t / 903.2963 if t <= 8.0 else ((t + 16.0) / 116.0) ** 3


def contrast_ratio(c1: RGB, c2: RGB) -> float:
    l1 = relative_luminance(c1)
    l2 = relative_luminance(c2)
    hi, lo = (l1, l2) if l1 >= l2 else (l2, l1)
    return (hi + 0.05) / (lo + 0.05)


def rgb_to_hsl(rgb: RGB) -> tuple[float, float, float]:
    """Return (hue_0_1, sat_0_1, light_0_1)."""
    h, l, s = colorsys.rgb_to_hls(rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0)
    return (h, s, l)


def hsl_to_rgb(h: float, s: float, l: float) -> RGB:
    r, g, b = colorsys.hls_to_rgb(h % 1.0, clamp(l, 0.0, 1.0), clamp(s, 0.0, 1.0))
    return (int(round(r * 255)), int(round(g * 255)), int(round(b * 255)))


def at_tone(rgb: RGB, target_tone: float) -> RGB:
    """Adjust color to exact M3 tone while preserving hue/chroma (mirrors Theme.qml)."""
    tt = clamp(target_tone, 0.0, 100.0)
    target_y = _y_at_tone(tt)
    y = relative_luminance(rgb)
    if y <= 1e-7:
        g = int(round(_lin_to_srgb(target_y) * 255))
        return (g, g, g)
    k = target_y / y
    lr = _srgb_to_lin(rgb[0] / 255.0) * k
    lg = _srgb_to_lin(rgb[1] / 255.0) * k
    lb = _srgb_to_lin(rgb[2] / 255.0) * k
    peak = max(lr, lg, lb)
    if peak > 1.0:
        lr /= peak
        lg /= peak
        lb /= peak
        yb = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
        w = 0.0 if yb >= 1.0 else clamp((target_y - yb) / (1.0 - yb), 0.0, 1.0)
        lr += (1.0 - lr) * w
        lg += (1.0 - lg) * w
        lb += (1.0 - lb) * w
    return (
        int(round(_lin_to_srgb(lr) * 255)),
        int(round(_lin_to_srgb(lg) * 255)),
        int(round(_lin_to_srgb(lb) * 255)),
    )


def tonal(hue: float, sat: float, tone: float) -> RGB:
    """Build a color at exact M3 tone from (hue, saturation)."""
    s = clamp(sat, 0.0, 1.0)
    base = hsl_to_rgb(hue, s, 0.5)
    return at_tone(base, tone)


def shift_hue(rgb: RGB, degrees: float) -> RGB:
    h, s, l = rgb_to_hsl(rgb)
    return hsl_to_rgb((h + degrees / 360.0) % 1.0, s, l)


def mix_rgb(a: RGB, b: RGB, t: float) -> RGB:
    t = clamp(t, 0.0, 1.0)
    return (
        int(round(a[0] * (1.0 - t) + b[0] * t)),
        int(round(a[1] * (1.0 - t) + b[1] * t)),
        int(round(a[2] * (1.0 - t) + b[2] * t)),
    )


def chroma_of(rgb: RGB) -> float:
    return (max(rgb) - min(rgb)) / 255.0


def ensure_contrast(fg: RGB, bg: RGB, min_ratio: float = 4.5, prefer_light: bool | None = None) -> RGB:
    """Walk fg tone away from bg until WCAG contrast >= min_ratio."""
    if contrast_ratio(fg, bg) >= min_ratio:
        return fg
    bg_tone = tone_of(bg)
    if prefer_light is None:
        go_light = bg_tone < 50.0
    else:
        go_light = prefer_light

    h, s, _ = rgb_to_hsl(fg)
    # Try preferred direction first, then opposite direction if impossible.
    directions = [go_light, not go_light]
    best = fg
    best_ratio = contrast_ratio(fg, bg)
    for light_dir in directions:
        start_tone = tone_of(fg)
        steps = 28
        end_tone = 99.0 if light_dir else 1.0
        for step in range(1, steps + 1):
            frac = step / steps
            t = start_tone + (end_tone - start_tone) * frac
            # Gently ease saturation near extremes so high-contrast ink stays clean.
            eff_s = s * (1.0 - 0.55 * frac) if (t > 90 or t < 12) else s
            cand = tonal(h, eff_s, t)
            ratio = contrast_ratio(cand, bg)
            if ratio > best_ratio:
                best = cand
                best_ratio = ratio
            if ratio >= min_ratio:
                return cand
    # Hard fallback to pure white or pure black if contrast still below target.
    w_ratio = contrast_ratio((255, 255, 255), bg)
    b_ratio = contrast_ratio((0, 0, 0), bg)
    return (255, 255, 255) if w_ratio >= b_ratio else (0, 0, 0)


# ---------------------------------------------------------------------------
# Atomic file writer
# ---------------------------------------------------------------------------


def atomic_write(path: Path, content: str) -> bool:
    """Atomically write UTF-8 text via sibling temp file + os.replace. Returns True if changed."""
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        try:
            if path.read_text(encoding="utf-8") == content:
                return False
        except OSError:
            pass
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=f".{path.name}.", suffix=".tmp")
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, path)
        return True
    except Exception:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass
        raise


# ---------------------------------------------------------------------------
# HyDE Theme Parsers (hypr.theme, waybar.theme, rofi.theme, wallbash/theme.dcol, kde.theme)
# ---------------------------------------------------------------------------

DEFAULT_HYPR_CONFIG: dict[str, Any] = {
    "active_border": "rgba(cba6f7ff) rgba(89b4faff) 45deg",
    "inactive_border": "rgba(45475acc) rgba(313244cc) 45deg",
    "gaps_in": 5,
    "gaps_out": 10,
    "border_size": 2,
    "rounding": 12,
    "active_opacity": 1.0,
    "inactive_opacity": 1.0,
    "shadow": {
        "enabled": True,
        "range": 16,
        "render_power": 3,
        "color": "rgba(11111bee)",
    },
    "blur": {
        "enabled": True,
        "size": 6,
        "passes": 3,
        "ignore_opacity": True,
        "new_optimizations": True,
        "xray": False,
        "vibrancy": 0.1696,
    },
}


def _parse_bool(raw: str) -> bool | None:
    low = raw.strip().lower()
    if low in ("true", "yes", "on", "1"):
        return True
    if low in ("false", "no", "off", "0"):
        return False
    return None


def _parse_int(raw: str) -> int | None:
    m = re.match(r"^(-?\d+)", raw.strip())
    return int(m.group(1)) if m else None


def _parse_float(raw: str) -> float | None:
    m = re.match(r"^(-?\d+(?:\.\d+)?)", raw.strip())
    return float(m.group(1)) if m else None


def _strip_hypr_comment(line: str) -> str:
    # Strip `# ...` comments while preserving `#rrggbb` only if inside quotes or hex color token.
    out: list[str] = []
    in_quote: str | None = None
    i = 0
    while i < len(line):
        ch = line[i]
        if in_quote:
            out.append(ch)
            if ch == in_quote:
                in_quote = None
        else:
            if ch in ("'", '"'):
                in_quote = ch
                out.append(ch)
            elif ch == "#":
                # Keep `#rrggbb` hex literals if immediately preceded by whitespace/`=`/`(` and followed by 6-8 hex chars
                tail = line[i + 1 :]
                if re.match(r"^[0-9a-fA-F]{6,8}\b", tail) and (i == 0 or line[i - 1] in " \t=(,"):
                    out.append(ch)
                else:
                    break
            else:
                out.append(ch)
        i += 1
    return "".join(out).strip()


def _extract_colors_from_border(expr: str) -> list[RGB]:
    found: list[RGB] = []
    for m in re.finditer(r"rgba?\(\s*([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?\s*\)", expr):
        found.append(hex_to_rgb("#" + m.group(1)))
    if not found:
        for m in re.finditer(r"0x(?:[0-9a-fA-F]{2})?([0-9a-fA-F]{6})\b", expr):
            found.append(hex_to_rgb("#" + m.group(1)))
    if not found:
        for m in re.finditer(r"#([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?\b", expr):
            found.append(hex_to_rgb("#" + m.group(1)))
    return found


def parse_hypr_theme(theme_dir: Path) -> tuple[dict[str, Any], dict[str, str], list[RGB]]:
    """
    Parse hypr.theme for visual Hyprland settings and allowed desktop theme vars
    (GTK_THEME, ICON_THEME, COLOR_SCHEME).
    """
    hypr = {
        "active_border": DEFAULT_HYPR_CONFIG["active_border"],
        "inactive_border": DEFAULT_HYPR_CONFIG["inactive_border"],
        "gaps_in": DEFAULT_HYPR_CONFIG["gaps_in"],
        "gaps_out": DEFAULT_HYPR_CONFIG["gaps_out"],
        "border_size": DEFAULT_HYPR_CONFIG["border_size"],
        "rounding": DEFAULT_HYPR_CONFIG["rounding"],
        "active_opacity": DEFAULT_HYPR_CONFIG["active_opacity"],
        "inactive_opacity": DEFAULT_HYPR_CONFIG["inactive_opacity"],
        "shadow": dict(DEFAULT_HYPR_CONFIG["shadow"]),
        "blur": dict(DEFAULT_HYPR_CONFIG["blur"]),
    }
    meta: dict[str, str] = {}
    accent_hints: list[RGB] = []

    hypr_file = theme_dir / "hypr.theme"
    if not hypr_file.is_file():
        return hypr, meta, accent_hints

    raw_text = hypr_file.read_text(encoding="utf-8", errors="ignore")
    # Allowed variable keys ONLY (strictly ignoring pointer/typography/login keys)
    allowed_vars = {"GTK_THEME", "ICON_THEME", "COLOR_SCHEME"}
    allowed_gsettings = {
        "gtk-theme": "GTK_THEME",
        "icon-theme": "ICON_THEME",
        "color-scheme": "COLOR_SCHEME",
    }

    stack: list[str] = []
    for raw_line in raw_text.splitlines():
        line = _strip_hypr_comment(raw_line)
        if not line:
            continue

        # Block opening: e.g. `general {` or `decoration:blur {`
        m_open = re.match(r"^([a-zA-Z0-9_.:-]+)\s*\{$", line)
        if m_open:
            stack.append(m_open.group(1).lower())
            continue
        if line == "}":
            if stack:
                stack.pop()
            continue

        # Variable assignment: `$GTK_THEME = ...`
        m_var = re.match(r"^\$([A-Za-z0-9_]+)\s*=\s*(.+)$", line)
        if m_var:
            vname = m_var.group(1).upper()
            vval = m_var.group(2).strip().strip("'\"")
            if vname in allowed_vars and vval and not vval.startswith("$"):
                meta[vname] = vval
            continue

        # Key = Value
        if "=" not in line:
            continue
        key, val = (part.strip() for part in line.split("=", 1))
        key_l = key.lower()

        # Legacy `exec = gsettings set org.gnome.desktop.interface <k> '<v>'`
        if key_l in ("exec", "exec-once") and "gsettings" in val and "org.gnome.desktop.interface" in val:
            m_gs = re.search(
                r"org\.gnome\.desktop\.interface\s+([a-z-]+)\s+['\"]?([^'\"\s]+)['\"]?",
                val,
            )
            if m_gs:
                gs_key = m_gs.group(1).lower()
                gs_val = m_gs.group(2).strip()
                if gs_key in allowed_gsettings and gs_val and not gs_val.startswith("$"):
                    meta[allowed_gsettings[gs_key]] = gs_val
            continue

        section = ".".join(stack)
        # Support colon-qualified flat keys like `general:gaps_in = 5`
        if ":" in key_l:
            parts = key_l.split(":")
            section = ".".join(parts[:-1])
            key_l = parts[-1]

        if section in ("general", ""):
            if key_l == "gaps_in":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["gaps_in"] = max(0, min(64, iv))
            elif key_l == "gaps_out":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["gaps_out"] = max(0, min(96, iv))
            elif key_l == "border_size":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["border_size"] = max(0, min(12, iv))
            elif key_l == "col.active_border":
                if not val.startswith("$"):
                    hypr["active_border"] = val
                    accent_hints.extend(_extract_colors_from_border(val))
            elif key_l == "col.inactive_border":
                if not val.startswith("$"):
                    hypr["inactive_border"] = val

        if section == "decoration":
            if key_l == "rounding":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["rounding"] = max(0, min(40, iv))
            elif key_l == "active_opacity":
                fv = _parse_float(val)
                if fv is not None:
                    hypr["active_opacity"] = clamp(fv, 0.2, 1.0)
            elif key_l == "inactive_opacity":
                fv = _parse_float(val)
                if fv is not None:
                    hypr["inactive_opacity"] = clamp(fv, 0.2, 1.0)
            elif key_l == "drop_shadow":
                bv = _parse_bool(val)
                if bv is not None:
                    hypr["shadow"]["enabled"] = bv
            elif key_l == "shadow_range":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["shadow"]["range"] = max(0, min(100, iv))
            elif key_l == "shadow_render_power":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["shadow"]["render_power"] = max(1, min(4, iv))
            elif key_l == "col.shadow":
                if not val.startswith("$"):
                    hypr["shadow"]["color"] = val
            elif key_l == "col.shadow_inactive":
                if not val.startswith("$"):
                    hypr["shadow"]["color_inactive"] = val

        if section in ("decoration.shadow", "shadow"):
            if key_l == "enabled":
                bv = _parse_bool(val)
                if bv is not None:
                    hypr["shadow"]["enabled"] = bv
            elif key_l == "range":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["shadow"]["range"] = max(0, min(100, iv))
            elif key_l == "render_power":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["shadow"]["render_power"] = max(1, min(4, iv))
            elif key_l == "color":
                if not val.startswith("$"):
                    hypr["shadow"]["color"] = val
            elif key_l == "color_inactive":
                if not val.startswith("$"):
                    hypr["shadow"]["color_inactive"] = val

        if section in ("decoration.blur", "blur"):
            if key_l == "enabled":
                bv = _parse_bool(val)
                if bv is not None:
                    hypr["blur"]["enabled"] = bv
            elif key_l == "size":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["blur"]["size"] = max(1, min(32, iv))
            elif key_l == "passes":
                iv = _parse_int(val)
                if iv is not None:
                    hypr["blur"]["passes"] = max(1, min(10, iv))
            elif key_l == "ignore_opacity":
                bv = _parse_bool(val)
                if bv is not None:
                    hypr["blur"]["ignore_opacity"] = bv
            elif key_l == "new_optimizations":
                bv = _parse_bool(val)
                if bv is not None:
                    hypr["blur"]["new_optimizations"] = bv
            elif key_l == "xray":
                bv = _parse_bool(val)
                if bv is not None:
                    hypr["blur"]["xray"] = bv
            elif key_l == "vibrancy":
                fv = _parse_float(val)
                if fv is not None:
                    hypr["blur"]["vibrancy"] = clamp(fv, 0.0, 1.0)

    return hypr, meta, accent_hints


def parse_waybar_theme(theme_dir: Path) -> dict[str, str]:
    """Extract @define-color <name> <raw_value> from waybar.theme / waybar.css."""
    colors: dict[str, str] = {}
    for fname in ("waybar.theme", "waybar.css"):
        fpath = theme_dir / fname
        if not fpath.is_file():
            continue
        for line in fpath.read_text(encoding="utf-8", errors="ignore").splitlines():
            m = re.match(r"^\s*@define-color\s+([A-Za-z0-9_-]+)\s+([^;]+);", line)
            if m:
                val = m.group(2).strip()
                if "<wallbash" not in val:
                    colors[m.group(1).strip()] = val
        if colors:
            break
    return colors


def parse_rofi_theme(theme_dir: Path) -> dict[str, str]:
    """Extract color properties from rofi.theme."""
    colors: dict[str, str] = {}
    fpath = theme_dir / "rofi.theme"
    if not fpath.is_file():
        return colors
    for line in fpath.read_text(encoding="utf-8", errors="ignore").splitlines():
        m = re.match(r"^\s*([a-zA-Z0-9_-]+)\s*:\s*([^;]+);", line)
        if m:
            key = m.group(1).strip()
            val = m.group(2).strip()
            if "<wallbash" not in val and key in (
                "main-bg",
                "main-fg",
                "main-br",
                "main-ex",
                "select-bg",
                "select-fg",
                "separatorcolor",
                "border-color",
            ):
                colors[key] = val
    return colors


def parse_dcol_file(theme_dir: Path) -> dict[str, str]:
    """Parse wallbash.dcol or theme.dcol if present in the theme directory."""
    dcol: dict[str, str] = {}
    candidates = [theme_dir / "wallbash.dcol", theme_dir / "theme.dcol"]
    for extra in sorted(theme_dir.glob("*.dcol")):
        if extra not in candidates:
            candidates.append(extra)
    for fpath in candidates:
        if not fpath.is_file():
            continue
        for line in fpath.read_text(encoding="utf-8", errors="ignore").splitlines():
            m = re.match(r'^\s*(dcol_[a-zA-Z0-9_]+)\s*=\s*"?([^"\s]+)"?', line)
            if m:
                dcol[m.group(1)] = m.group(2)
        if dcol:
            break
    return dcol


def parse_kde_theme(theme_dir: Path) -> dict[str, RGB]:
    """Extract optional fallback colors from kde.theme."""
    out: dict[str, RGB] = {}
    fpath = theme_dir / "kde.theme"
    if not fpath.is_file():
        return out
    section = ""
    for line in fpath.read_text(encoding="utf-8", errors="ignore").splitlines():
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            section = s[1:-1]
            continue
        if "=" not in s:
            continue
        k, v = (p.strip() for p in s.split("=", 1))
        m = re.match(r"^(\d+)\s*,\s*(\d+)\s*,\s*(\d+)$", v)
        if m:
            rgb = (
                int(clamp(int(m.group(1)), 0, 255)),
                int(clamp(int(m.group(2)), 0, 255)),
                int(clamp(int(m.group(3)), 0, 255)),
            )
            out[f"{section}.{k}"] = rgb
    return out


# ---------------------------------------------------------------------------
# Wallbash ImageMagick Color Extractor
# ---------------------------------------------------------------------------


def extract_wallbash_colors(wallpaper: Path, mode: int) -> dict[str, Any]:
    """
    Extract dominant colors and dark/light polarity from wallpaper using ImageMagick `magick`.
    mode: 1=Auto, 2=Dark, 3=Light
    """
    if not wallpaper.is_file():
        raise FileNotFoundError(f"Wallpaper not found: {wallpaper}")
    magick_bin = shutil.which("magick")
    if not magick_bin:
        raise RuntimeError("ImageMagick `magick` binary not found in PATH")

    img_spec = f"{wallpaper}[0]"
    magick_cmd = [magick_bin, "-limit", "thread", os.environ.get("HYDE_MAGICK_THREADS", "2")]

    # 1. Mean grayscale brightness (0..1)
    bri_proc = subprocess.run(
        [*magick_cmd, img_spec, "-alpha", "off", "-resize", "256x256>", "-colorspace", "gray", "-format", "%[fx:mean]", "info:"],
        capture_output=True,
        text=True,
        check=True,
    )
    mean_bri = float(bri_proc.stdout.strip() or "0.25")

    # 2. Mean HSL saturation (0..1) to detect monochrome wallpapers
    sat_proc = subprocess.run(
        [
            *magick_cmd,
            img_spec,
            "-alpha",
            "off",
            "-resize",
            "256x256>",
            "-colorspace",
            "HSL",
            "-channel",
            "g",
            "-separate",
            "+channel",
            "-format",
            "%[fx:mean]",
            "info:",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    mean_sat = float(sat_proc.stdout.strip() or "0.35")
    is_mono = mean_sat < 0.10

    # 3. K-means dominant color clusters (mirrors HyDE wallbash.sh approach)
    hist_proc = subprocess.run(
        [
            *magick_cmd,
            img_spec,
            "-alpha",
            "off",
            "-resize",
            "256x256>",
            "-depth",
            "8",
            "-fuzz",
            "35%",
            "+dither",
            "-kmeans",
            "6",
            "-depth",
            "8",
            "-format",
            "%c",
            "histogram:info:",
        ],
        capture_output=True,
        text=True,
        check=True,
    )

    clusters: list[tuple[int, RGB]] = []
    for line in hist_proc.stdout.splitlines():
        m = re.match(r"^\s*(\d+):.*#([0-9a-fA-F]{6})", line)
        if m:
            clusters.append((int(m.group(1)), hex_to_rgb("#" + m.group(2))))

    if not clusters:
        # Ultra-safe single-pixel average fallback
        avg_proc = subprocess.run(
            [*magick_cmd, img_spec, "-alpha", "off", "-resize", "1x1!", "-depth", "8", "-format", "%[hex:u.p{0,0}]", "info:"],
            capture_output=True,
            text=True,
            check=True,
        )
        hex_str = avg_proc.stdout.strip()[:6]
        clusters = [(1, hex_to_rgb("#" + (hex_str if len(hex_str) == 6 else "7aa2f7")))]

    clusters.sort(key=lambda item: item[0], reverse=True)

    # Determine dark/light
    if mode == 1:
        is_light = mean_bri >= 0.50
    elif mode == 2:
        is_light = False
    elif mode == 3:
        is_light = True
    else:
        is_light = mean_bri >= 0.50

    # Score clusters for vibrant accent selection (chroma * weight, avoiding near-black/near-white)
    def accent_score(item: tuple[int, RGB]) -> float:
        cnt, rgb = item
        h, s, l = rgb_to_hsl(rgb)
        c = chroma_of(rgb)
        # Prefer moderate lightness and solid saturation
        l_factor = 1.0 - abs(l - 0.52) * 1.4
        l_factor = max(0.15, l_factor)
        return (c * 1.6 + s * 0.7 + 0.05) * l_factor * math.log1p(cnt)

    ranked_accents = sorted(clusters, key=accent_score, reverse=True)
    primary_seed = ranked_accents[0][1]

    # Pick secondary cluster with distinct hue (>= 28 deg away), else shift hue
    p_h, p_s, _ = rgb_to_hsl(primary_seed)
    secondary_seed: RGB | None = None
    tertiary_seed: RGB | None = None
    for _, cand in ranked_accents[1:]:
        ch, cs, _ = rgb_to_hsl(cand)
        hue_diff = abs(((ch - p_h + 0.5) % 1.0) - 0.5) * 360.0
        if secondary_seed is None and hue_diff >= 28.0 and (is_mono or cs >= 0.14):
            secondary_seed = cand
        elif tertiary_seed is None and hue_diff >= 55.0 and (is_mono or cs >= 0.14):
            tertiary_seed = cand

    if secondary_seed is None:
        secondary_seed = shift_hue(primary_seed, -32.0)
    if tertiary_seed is None:
        tertiary_seed = shift_hue(primary_seed, 42.0)

    # Surface seed: darkest cluster in dark mode, lightest in light mode
    by_tone = sorted((rgb for _, rgb in clusters), key=tone_of)
    surface_seed = by_tone[-1] if is_light else by_tone[0]

    return {
        "is_light": is_light,
        "is_mono": is_mono,
        "mean_brightness": mean_bri,
        "mean_saturation": mean_sat,
        "source": primary_seed,
        "primary": primary_seed,
        "secondary": secondary_seed,
        "tertiary": tertiary_seed,
        "surface_seed": surface_seed,
    }


# ---------------------------------------------------------------------------
# Material 3 Palette Synthesis (36 Lucid Quickshell keys + GTK/Qt/Rofi)
# ---------------------------------------------------------------------------


def build_m3_palette(
    *,
    is_light: bool,
    primary_seed: RGB,
    secondary_seed: RGB | None = None,
    tertiary_seed: RGB | None = None,
    surface_seed: RGB | None = None,
    text_seed: RGB | None = None,
    preserve_static_surface: bool = False,
    is_mono: bool = False,
) -> dict[str, RGB]:
    """
    Synthesize all 36 Material 3 color tokens required by Lucid Quickshell
    (plus fixed_dim/on_fixed for GTK) with guaranteed WCAG AA/AAA contrast.
    """
    p_h, p_s, _ = rgb_to_hsl(primary_seed)
    if is_mono:
        p_s = min(p_s, 0.08)
    else:
        p_s = clamp(p_s, 0.38, 0.88)

    if secondary_seed is not None:
        s_h, s_s, _ = rgb_to_hsl(secondary_seed)
        s_s = min(s_s, 0.08) if is_mono else clamp(s_s, 0.24, 0.65)
    else:
        s_h = (p_h - 24.0 / 360.0) % 1.0
        s_s = min(p_s * 0.55, 0.08 if is_mono else 0.45)

    if tertiary_seed is not None:
        t_h, t_s, _ = rgb_to_hsl(tertiary_seed)
        t_s = min(t_s, 0.08) if is_mono else clamp(t_s, 0.32, 0.72)
    else:
        t_h = (p_h + 48.0 / 360.0) % 1.0
        t_s = min(p_s * 0.85, 0.08 if is_mono else 0.60)

    # Neutral hue gently follows surface_seed or primary
    if surface_seed is not None:
        n_h, n_s_raw, _ = rgb_to_hsl(surface_seed)
        n_s = min(n_s_raw, 0.05) if is_mono else clamp(n_s_raw, 0.05, 0.26)
    else:
        n_h = p_h
        n_s = 0.03 if is_mono else clamp(p_s * 0.22, 0.06, 0.20)
    nv_s = 0.04 if is_mono else clamp(n_s * 1.35, 0.08, 0.30)

    # Harmonize error red gently toward primary hue (up to 12 deg)
    err_h = 0.02
    hue_delta = (((p_h - err_h + 0.5) % 1.0) - 0.5) * 360.0
    err_h = (err_h + clamp(hue_delta * 0.3, -12.0, 12.0) / 360.0) % 1.0

    if not is_light:
        # ---- DARK MODE (surface tone MUST be <= 50 for Theme.qml isLight == false) ----
        if preserve_static_surface and surface_seed is not None:
            st = tone_of(surface_seed)
            base_tone = clamp(st, 6.0, 18.0)
            surface = at_tone(surface_seed, base_tone)
        else:
            base_tone = 10.5
            surface = tonal(n_h, n_s, base_tone)

        surface_dim = tonal(n_h, n_s, max(4.5, base_tone - 2.5))
        surface_bright = tonal(n_h, n_s, min(30.0, base_tone + 14.0))
        surface_container_lowest = tonal(n_h, n_s, max(3.5, base_tone - 4.0))
        surface_container_low = tonal(n_h, n_s, min(20.0, base_tone + 2.0))
        surface_container = tonal(n_h, n_s, min(23.0, base_tone + 5.0))
        surface_container_high = tonal(n_h, n_s, min(28.0, base_tone + 9.5))
        surface_container_highest = tonal(n_h, n_s, min(33.0, base_tone + 14.5))
        surface_variant = tonal(n_h, nv_s, min(35.0, base_tone + 16.0))

        # Primary / Secondary / Tertiary accents
        if preserve_static_surface:
            # Preserve theme's primary hue/sat while ensuring legibility on dark surfaces
            pt = tone_of(primary_seed)
            primary = at_tone(primary_seed, clamp(pt, 66.0, 84.0))
        else:
            primary = tonal(p_h, p_s, 78.0)
        primary = ensure_contrast(primary, surface, 4.5, prefer_light=True)
        on_primary = ensure_contrast(tonal(p_h, min(p_s, 0.55), 18.0), primary, 4.5, prefer_light=False)
        primary_container = tonal(p_h, clamp(p_s * 0.72, 0.16, 0.62), 28.0)
        on_primary_container = ensure_contrast(tonal(p_h, min(p_s, 0.55), 92.0), primary_container, 4.5, prefer_light=True)
        inverse_primary = tonal(p_h, p_s, 40.0)

        primary_fixed_dim = primary
        on_primary_fixed = ensure_contrast(tonal(p_h, min(p_s, 0.60), 14.0), primary_fixed_dim, 4.5, prefer_light=False)

        secondary = ensure_contrast(tonal(s_h, s_s, 76.0), surface, 4.5, prefer_light=True)
        on_secondary = ensure_contrast(tonal(s_h, min(s_s, 0.45), 18.0), secondary, 4.5, prefer_light=False)
        secondary_container = tonal(s_h, clamp(s_s * 0.65, 0.12, 0.50), 27.0)
        on_secondary_container = ensure_contrast(tonal(s_h, min(s_s, 0.45), 90.0), secondary_container, 4.5, prefer_light=True)

        tertiary = ensure_contrast(tonal(t_h, t_s, 78.0), surface, 4.5, prefer_light=True)
        on_tertiary = ensure_contrast(tonal(t_h, min(t_s, 0.50), 18.0), tertiary, 4.5, prefer_light=False)
        tertiary_container = tonal(t_h, clamp(t_s * 0.65, 0.14, 0.55), 29.0)
        on_tertiary_container = ensure_contrast(tonal(t_h, min(t_s, 0.50), 91.0), tertiary_container, 4.5, prefer_light=True)

        error = tonal(err_h, 0.85, 78.0)
        on_error = ensure_contrast(tonal(err_h, 0.80, 18.0), error, 4.5, prefer_light=False)
        error_container = tonal(err_h, 0.72, 28.0)
        on_error_container = ensure_contrast(tonal(err_h, 0.70, 92.0), error_container, 4.5, prefer_light=True)

        # Text & outlines
        on_surface_base = text_seed if (preserve_static_surface and text_seed is not None) else tonal(n_h, min(n_s, 0.18), 90.0)
        on_surface = ensure_contrast(on_surface_base, surface, 7.0, prefer_light=True)
        on_surface = ensure_contrast(on_surface, surface_container_high, 4.8, prefer_light=True)
        on_surface_variant = ensure_contrast(tonal(n_h, nv_s, 76.0), surface_container, 4.5, prefer_light=True)

        outline = tonal(n_h, nv_s, 56.0)
        outline_variant = tonal(n_h, nv_s, 30.0)
        inverse_surface = tonal(n_h, min(n_s, 0.16), 90.0)
        inverse_on_surface = ensure_contrast(tonal(n_h, n_s, 18.0), inverse_surface, 7.0, prefer_light=False)
    else:
        # ---- LIGHT MODE (surface tone MUST be > 50 for Theme.qml isLight == true) ----
        if preserve_static_surface and surface_seed is not None:
            st = tone_of(surface_seed)
            base_tone = clamp(st, 91.0, 98.0)
            surface = at_tone(surface_seed, base_tone)
        else:
            base_tone = 96.5
            surface = tonal(n_h, min(n_s, 0.20), base_tone)

        surface_dim = tonal(n_h, min(n_s, 0.20), max(82.0, base_tone - 8.5))
        surface_bright = tonal(n_h, min(n_s, 0.14), min(99.5, base_tone + 2.5))
        surface_container_lowest = tonal(n_h, min(n_s, 0.10), 99.5)
        surface_container_low = tonal(n_h, min(n_s, 0.18), max(89.0, base_tone - 2.0))
        surface_container = tonal(n_h, min(n_s, 0.20), max(87.0, base_tone - 4.0))
        surface_container_high = tonal(n_h, min(n_s, 0.22), max(84.0, base_tone - 6.5))
        surface_container_highest = tonal(n_h, min(n_s, 0.24), max(81.0, base_tone - 9.0))
        surface_variant = tonal(n_h, nv_s, max(82.0, base_tone - 8.0))

        if preserve_static_surface:
            pt = tone_of(primary_seed)
            primary = at_tone(primary_seed, clamp(pt, 32.0, 48.0))
        else:
            primary = tonal(p_h, p_s, 40.0)
        primary = ensure_contrast(primary, surface, 4.5, prefer_light=False)
        on_primary = ensure_contrast(tonal(p_h, min(p_s, 0.30), 98.0), primary, 4.5, prefer_light=True)
        primary_container = tonal(p_h, clamp(p_s * 0.72, 0.18, 0.65), 88.0)
        on_primary_container = ensure_contrast(tonal(p_h, min(p_s, 0.60), 14.0), primary_container, 4.5, prefer_light=False)
        inverse_primary = tonal(p_h, p_s, 80.0)

        primary_fixed_dim = primary
        on_primary_fixed = ensure_contrast(tonal(p_h, min(p_s, 0.30), 98.0), primary_fixed_dim, 4.5, prefer_light=True)

        secondary = ensure_contrast(tonal(s_h, s_s, 42.0), surface, 4.5, prefer_light=False)
        on_secondary = ensure_contrast(tonal(s_h, min(s_s, 0.30), 98.0), secondary, 4.5, prefer_light=True)
        secondary_container = tonal(s_h, clamp(s_s * 0.62, 0.14, 0.50), 88.0)
        on_secondary_container = ensure_contrast(tonal(s_h, min(s_s, 0.50), 14.0), secondary_container, 4.5, prefer_light=False)

        tertiary = ensure_contrast(tonal(t_h, t_s, 42.0), surface, 4.5, prefer_light=False)
        on_tertiary = ensure_contrast(tonal(t_h, min(t_s, 0.30), 98.0), tertiary, 4.5, prefer_light=True)
        tertiary_container = tonal(t_h, clamp(t_s * 0.65, 0.16, 0.55), 88.0)
        on_tertiary_container = ensure_contrast(tonal(t_h, min(t_s, 0.55), 14.0), tertiary_container, 4.5, prefer_light=False)

        error = tonal(err_h, 0.80, 40.0)
        on_error = ensure_contrast((255, 255, 255), error, 4.5, prefer_light=True)
        error_container = tonal(err_h, 0.80, 90.0)
        on_error_container = ensure_contrast(tonal(err_h, 0.80, 14.0), error_container, 4.5, prefer_light=False)

        on_surface_base = text_seed if (preserve_static_surface and text_seed is not None) else tonal(n_h, min(n_s, 0.18), 12.0)
        on_surface = ensure_contrast(on_surface_base, surface, 7.0, prefer_light=False)
        on_surface = ensure_contrast(on_surface, surface_container_highest, 4.8, prefer_light=False)
        on_surface_variant = ensure_contrast(tonal(n_h, nv_s, 30.0), surface_container, 4.5, prefer_light=False)

        outline = tonal(n_h, nv_s, 48.0)
        outline_variant = tonal(n_h, nv_s, 78.0)
        inverse_surface = tonal(n_h, min(n_s, 0.16), 18.0)
        inverse_on_surface = ensure_contrast(tonal(n_h, n_s, 94.0), inverse_surface, 7.0, prefer_light=True)

    return {
        "source_color": primary_seed,
        "primary": primary,
        "on_primary": on_primary,
        "primary_container": primary_container,
        "on_primary_container": on_primary_container,
        "inverse_primary": inverse_primary,
        "secondary": secondary,
        "on_secondary": on_secondary,
        "secondary_container": secondary_container,
        "on_secondary_container": on_secondary_container,
        "tertiary": tertiary,
        "on_tertiary": on_tertiary,
        "tertiary_container": tertiary_container,
        "on_tertiary_container": on_tertiary_container,
        "error": error,
        "on_error": on_error,
        "error_container": error_container,
        "on_error_container": on_error_container,
        "surface": surface,
        "on_surface": on_surface,
        "surface_variant": surface_variant,
        "on_surface_variant": on_surface_variant,
        "surface_dim": surface_dim,
        "surface_bright": surface_bright,
        "surface_tint": primary,
        "surface_container_lowest": surface_container_lowest,
        "surface_container_low": surface_container_low,
        "surface_container": surface_container,
        "surface_container_high": surface_container_high,
        "surface_container_highest": surface_container_highest,
        "outline": outline,
        "outline_variant": outline_variant,
        "inverse_surface": inverse_surface,
        "inverse_on_surface": inverse_on_surface,
        "shadow": (0, 0, 0),
        "scrim": (0, 0, 0),
        # Internal GTK helper tokens (excluded from matugen.json)
        "_primary_fixed_dim": primary_fixed_dim,
        "_on_primary_fixed": on_primary_fixed,
    }


MATUGEN_KEYS = (
    "source_color",
    "primary",
    "on_primary",
    "primary_container",
    "on_primary_container",
    "inverse_primary",
    "secondary",
    "on_secondary",
    "secondary_container",
    "on_secondary_container",
    "tertiary",
    "on_tertiary",
    "tertiary_container",
    "on_tertiary_container",
    "error",
    "on_error",
    "error_container",
    "on_error_container",
    "surface",
    "on_surface",
    "surface_variant",
    "on_surface_variant",
    "surface_dim",
    "surface_bright",
    "surface_tint",
    "surface_container_lowest",
    "surface_container_low",
    "surface_container",
    "surface_container_high",
    "surface_container_highest",
    "outline",
    "outline_variant",
    "inverse_surface",
    "inverse_on_surface",
    "shadow",
    "scrim",
)


# ---------------------------------------------------------------------------
# Output Generators
# ---------------------------------------------------------------------------


def render_matugen_json(palette: dict[str, RGB]) -> str:
    data = {k: rgb_to_hex(palette[k]) for k in MATUGEN_KEYS}
    return json.dumps(data, indent=2) + "\n"


def render_rofi_theme(
    palette: dict[str, RGB],
    rofi_overrides: dict[str, str] | None,
    use_static: bool,
) -> str:
    ov = rofi_overrides if (use_static and rofi_overrides) else {}
    main_bg = ov.get("main-bg", rgb_to_hex8(palette["surface_dim"], 0.92))
    main_fg = ov.get("main-fg", rgb_to_hex8(palette["on_surface"], 1.0))
    main_br = ov.get("main-br", rgb_to_hex8(palette["primary"], 0.95))
    main_ex = ov.get("main-ex", rgb_to_hex8(palette["secondary"], 1.0))
    select_bg = ov.get("select-bg", rgb_to_hex8(palette["primary"], 0.95))
    select_fg = ov.get("select-fg", rgb_to_hex8(palette["on_primary"], 1.0))
    sep_col = ov.get("separatorcolor", "transparent")
    border_col = ov.get("border-color", main_br)

    return (
        "/* Auto-generated by hyde-hybrid color_bridge.py */\n"
        "* {\n"
        f"    main-bg:            {main_bg};\n"
        f"    main-fg:            {main_fg};\n"
        f"    main-br:            {main_br};\n"
        f"    main-ex:            {main_ex};\n"
        f"    select-bg:          {select_bg};\n"
        f"    select-fg:          {select_fg};\n"
        f"    separatorcolor:     {sep_col};\n"
        f"    border-color:       {border_col};\n"
        "}\n"
    )


def _lua_str(val: str) -> str:
    escaped = val.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", "")
    return f'"{escaped}"'


def _lua_bool(val: bool) -> str:
    return "true" if val else "false"


def _normalize_hypr_color(raw: str) -> str:
    """Normalize a single Hyprland color token into `rgba(rrggbbaa)`."""
    s = raw.strip()
    m = re.match(r"^rgba\(\s*([0-9a-fA-F]{8})\s*\)$", s)
    if m:
        return f"rgba({m.group(1).lower()})"
    m = re.match(r"^rgb\(\s*([0-9a-fA-F]{6})\s*\)$", s)
    if m:
        return f"rgba({m.group(1).lower()}ff)"
    # Hyprland 0xAARRGGBB literal -> rgba(RRGGBBAA)
    m = re.match(r"^0x([0-9a-fA-F]{2})([0-9a-fA-F]{6})$", s)
    if m:
        return f"rgba({m.group(2).lower()}{m.group(1).lower()})"
    m = re.match(r"^0x([0-9a-fA-F]{6})$", s)
    if m:
        return f"rgba({m.group(1).lower()}ff)"
    m = re.match(r"^#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$", s)
    if m:
        aa = (m.group(2) or "ff").lower()
        return f"rgba({m.group(1).lower()}{aa})"
    return s


def _parse_hypr_gradient(expr: str) -> tuple[list[str], int]:
    """Parse a Hyprland border gradient string into ([rgba(...)], angle_deg)."""
    colors: list[str] = []
    angle = 45
    angle_m = re.search(r"(-?\d+(?:\.\d+)?)\s*deg\b", expr, re.IGNORECASE)
    if angle_m:
        angle = int(round(float(angle_m.group(1))))
    for m in re.finditer(
        r"rgba\(\s*[0-9a-fA-F]{8}\s*\)|rgb\(\s*[0-9a-fA-F]{6}\s*\)|0x[0-9a-fA-F]{6,8}\b|#[0-9a-fA-F]{6,8}\b",
        expr,
    ):
        colors.append(_normalize_hypr_color(m.group(0)))
    if not colors:
        colors = ["rgba(cba6f7ff)"]
    return colors, angle


def _lua_gradient(expr: str) -> str:
    """Format a Hyprland 0.57.2 Lua HL.Gradient table: { colors = { ... }, angle = N }."""
    colors, angle = _parse_hypr_gradient(expr)
    cols_lua = ", ".join(_lua_str(c) for c in colors)
    return f"{{ colors = {{ {cols_lua} }}, angle = {angle} }}"


def render_hypr_lua(hypr: dict[str, Any], palette: dict[str, RGB], dynamic_borders: bool) -> str:
    active_border = hypr["active_border"]
    inactive_border = hypr["inactive_border"]
    shadow_color = _normalize_hypr_color(str(hypr["shadow"]["color"]))

    if dynamic_borders:
        active_border = f"{rgb_to_hypr_rgba(palette['primary'], 1.0)} {rgb_to_hypr_rgba(palette['secondary'], 1.0)} 45deg"
        inactive_border = f"{rgb_to_hypr_rgba(palette['outline_variant'], 0.80)} {rgb_to_hypr_rgba(palette['surface_container'], 0.80)} 45deg"
        shadow_color = rgb_to_hypr_rgba(palette["shadow"], 0.65)

    sh = hypr["shadow"]
    bl = hypr["blur"]

    shadow_lines = [
        f"        enabled = {_lua_bool(bool(sh.get('enabled', True)))},",
        f"        range = {int(sh.get('range', 16))},",
        f"        render_power = {int(sh.get('render_power', 3))},",
        f"        color = {_lua_str(shadow_color)},",
    ]
    if "color_inactive" in sh and sh["color_inactive"]:
        shadow_lines.append(
            f"        color_inactive = {_lua_str(_normalize_hypr_color(str(sh['color_inactive'])))},"
        )

    blur_lines = [
        f"        enabled = {_lua_bool(bool(bl.get('enabled', True)))},",
        f"        size = {int(bl.get('size', 6))},",
        f"        passes = {int(bl.get('passes', 3))},",
        f"        ignore_opacity = {_lua_bool(bool(bl.get('ignore_opacity', True)))},",
        f"        new_optimizations = {_lua_bool(bool(bl.get('new_optimizations', True)))},",
        f"        xray = {_lua_bool(bool(bl.get('xray', False)))},",
        f"        vibrancy = {float(bl.get('vibrancy', 0.1696)):.4f},",
    ]

    return (
        "-- Auto-generated by hyde-hybrid color_bridge.py\n"
        "return {\n"
        f"    active_border = {_lua_gradient(str(active_border))},\n"
        f"    inactive_border = {_lua_gradient(str(inactive_border))},\n"
        f"    gaps_in = {int(hypr.get('gaps_in', 5))},\n"
        f"    gaps_out = {int(hypr.get('gaps_out', 10))},\n"
        f"    border_size = {int(hypr.get('border_size', 2))},\n"
        f"    rounding = {int(hypr.get('rounding', 12))},\n"
        f"    active_opacity = {float(hypr.get('active_opacity', 1.0)):.2f},\n"
        f"    inactive_opacity = {float(hypr.get('inactive_opacity', 1.0)):.2f},\n"
        "    shadow = {\n"
        + "\n".join(shadow_lines)
        + "\n    },\n"
        "    blur = {\n"
        + "\n".join(blur_lines)
        + "\n    },\n"
        "}\n"
    )


def render_gtk_colors_css(palette: dict[str, RGB]) -> str:
    """Matches Lucid's matugen gtk-colors.css @define-color tokens exactly."""
    p_dim = rgb_to_hex(palette["_primary_fixed_dim"])
    on_p_fix = rgb_to_hex(palette["_on_primary_fixed"])
    s_dim = rgb_to_hex(palette["surface_dim"])
    surf = rgb_to_hex(palette["surface"])
    on_surf = rgb_to_hex(palette["on_surface"])
    return (
        "/*\n"
        " * GTK Colors\n"
        " * Generated by hyde-hybrid color_bridge.py\n"
        " */\n\n"
        f"@define-color accent_color {p_dim};\n"
        f"@define-color accent_fg_color {on_p_fix};\n"
        f"@define-color accent_bg_color {p_dim};\n"
        f"@define-color window_bg_color {s_dim};\n"
        f"@define-color window_fg_color {on_surf};\n"
        f"@define-color headerbar_bg_color {s_dim};\n"
        f"@define-color headerbar_fg_color {on_surf};\n"
        f"@define-color popover_bg_color {s_dim};\n"
        f"@define-color popover_fg_color {on_surf};\n"
        f"@define-color view_bg_color {surf};\n"
        f"@define-color view_fg_color {on_surf};\n"
        f"@define-color card_bg_color {surf};\n"
        f"@define-color card_fg_color {on_surf};\n"
        "@define-color sidebar_bg_color @window_bg_color;\n"
        "@define-color sidebar_fg_color @window_fg_color;\n"
        "@define-color sidebar_border_color @window_bg_color;\n"
        "@define-color sidebar_backdrop_color @window_bg_color;\n"
    )


def render_qt6ct_colors_conf(palette: dict[str, RGB]) -> str:
    """Matches Lucid's matugen qt6ct-colors.conf 21 QPalette::ColorRole entries exactly."""
    h = lambda k: f"#ff{rgb_to_hex_stripped(palette[k])}"
    active = ", ".join(
        [
            h("on_surface"),
            h("surface_container_high"),
            h("surface_container_highest"),
            h("surface_container_high"),
            h("surface_container_lowest"),
            h("surface_container"),
            h("on_surface"),
            h("on_surface"),
            h("on_surface"),
            h("surface_container_low"),
            h("surface"),
            h("shadow"),
            h("primary"),
            h("on_primary"),
            h("primary"),
            h("tertiary"),
            h("surface_container"),
            h("surface"),
            h("surface_container_highest"),
            h("on_surface"),
            h("on_surface_variant"),
        ]
    )
    disabled = ", ".join(
        [
            h("outline"),
            h("surface_container"),
            h("surface_container_highest"),
            h("surface_container_high"),
            h("surface_container_lowest"),
            h("surface_container"),
            h("outline"),
            h("outline"),
            h("outline"),
            h("surface_container_low"),
            h("surface"),
            h("shadow"),
            h("surface_container_highest"),
            h("outline"),
            h("outline"),
            h("outline"),
            h("surface_container"),
            h("surface"),
            h("surface_container_highest"),
            h("on_surface"),
            h("outline"),
        ]
    )
    return (
        "[ColorScheme]\n"
        "; Generated by hyde-hybrid color_bridge.py\n"
        "; order is QPalette::ColorRole: WindowText, Button, Light, Midlight, Dark, Mid,\n"
        "; Text, BrightText, ButtonText, Base, Window, Shadow, Highlight, HighlightedText,\n"
        "; Link, LinkVisited, AlternateBase, NoRole, ToolTipBase, ToolTipText, PlaceholderText\n"
        f"active_colors={active}\n"
        f"inactive_colors={active}\n"
        f"disabled_colors={disabled}\n"
    )


# ---------------------------------------------------------------------------
# Safe gsettings & reload helpers (NEVER modifies pointer/typography/login)
# ---------------------------------------------------------------------------


def _theme_dir_exists(name: str, search_dirs: list[Path]) -> bool:
    if not name or "/" in name or name in (".", ".."):
        return False
    return any((base / name).is_dir() for base in search_dirs)


def apply_safe_gsettings(is_light: bool, meta: dict[str, str]) -> None:
    gsettings_bin = shutil.which("gsettings")
    if not gsettings_bin:
        return
    home = Path.home()
    scheme = "prefer-light" if is_light else "prefer-dark"
    subprocess.run(
        [gsettings_bin, "set", "org.gnome.desktop.interface", "color-scheme", scheme],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )

    gtk_theme = meta.get("GTK_THEME", "").strip()
    if _theme_dir_exists(
        gtk_theme,
        [Path("/usr/share/themes"), home / ".themes", home / ".local/share/themes"],
    ):
        subprocess.run(
            [gsettings_bin, "set", "org.gnome.desktop.interface", "gtk-theme", gtk_theme],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )

    icon_theme = meta.get("ICON_THEME", "").strip()
    if _theme_dir_exists(
        icon_theme,
        [Path("/usr/share/icons"), home / ".icons", home / ".local/share/icons"],
    ):
        subprocess.run(
            [gsettings_bin, "set", "org.gnome.desktop.interface", "icon-theme", icon_theme],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )


def trigger_reloads(qt6ct_conf: Path, hypr_changed: bool, force_hypr_reload: bool) -> None:
    # Touch qt6ct.conf mtime without modifying its contents
    if qt6ct_conf.is_file():
        try:
            os.utime(qt6ct_conf, None)
        except OSError:
            pass

    # Reload Hyprland when hypr theme changed or requested
    if (hypr_changed or force_hypr_reload) and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        hyprctl_bin = shutil.which("hyprctl")
        if hyprctl_bin:
            subprocess.run(
                [hyprctl_bin, "reload"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )


# ---------------------------------------------------------------------------
# Main Orchestration
# ---------------------------------------------------------------------------


def normalize_mode(raw: Any) -> int:
    if isinstance(raw, int) and raw in (0, 1, 2, 3):
        return raw
    s = str(raw).strip().lower()
    mapping = {"0": 0, "theme": 0, "1": 1, "auto": 1, "2": 2, "dark": 2, "3": 3, "light": 3}
    if s in mapping:
        return mapping[s]
    return 0


def resolve_static_seeds(
    meta: dict[str, str],
    waybar_raw: dict[str, str],
    rofi_raw: dict[str, str],
    dcol_raw: dict[str, str],
    kde_raw: dict[str, RGB],
    accent_hints: list[RGB],
) -> dict[str, Any]:
    """Assemble static theme color seeds from parsed HyDE theme files."""

    def pick_color(*candidates: str | RGB | None) -> RGB | None:
        for cand in candidates:
            if cand is None:
                continue
            if isinstance(cand, tuple):
                return cand
            parsed = parse_any_color(cand)
            if parsed is not None:
                return parsed
        return None

    surface_seed = pick_color(
        waybar_raw.get("main-bg"),
        rofi_raw.get("main-bg"),
        dcol_raw.get("dcol_pry1"),
        kde_raw.get("Colors:Window.BackgroundNormal"),
    )
    text_seed = pick_color(
        waybar_raw.get("main-fg"),
        rofi_raw.get("main-fg"),
        dcol_raw.get("dcol_txt1"),
        kde_raw.get("Colors:Window.ForegroundNormal"),
    )
    primary_seed = pick_color(
        waybar_raw.get("accent"),
        waybar_raw.get("wb-act-bg"),
        rofi_raw.get("main-br"),
        rofi_raw.get("select-bg"),
        accent_hints[0] if len(accent_hints) > 0 else None,
        dcol_raw.get("dcol_pry4"),
        dcol_raw.get("dcol_4xa7"),
        kde_raw.get("Colors:Selection.BackgroundNormal"),
    )
    secondary_seed = pick_color(
        accent_hints[1] if len(accent_hints) > 1 else None,
        waybar_raw.get("wb-hvr-bg"),
        rofi_raw.get("main-ex"),
        dcol_raw.get("dcol_pry3"),
    )
    tertiary_seed = pick_color(
        accent_hints[2] if len(accent_hints) > 2 else None,
        dcol_raw.get("dcol_pry2"),
    )

    # Determine dark/light polarity
    color_scheme = meta.get("COLOR_SCHEME", "").lower()
    if "light" in color_scheme:
        is_light = True
    elif "dark" in color_scheme:
        is_light = False
    elif dcol_raw.get("dcol_mode", "").lower() in ("light", "dark"):
        is_light = dcol_raw["dcol_mode"].lower() == "light"
    elif surface_seed is not None:
        is_light = tone_of(surface_seed) > 50.0
    else:
        is_light = False

    has_static = any(x is not None for x in (surface_seed, primary_seed, text_seed))
    return {
        "has_static": has_static,
        "is_light": is_light,
        "surface_seed": surface_seed,
        "text_seed": text_seed,
        "primary_seed": primary_seed,
        "secondary_seed": secondary_seed,
        "tertiary_seed": tertiary_seed,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="HyDE x Lucid Hybrid Color Bridge & Wallbash Engine")
    parser.add_argument("--state", type=Path, default=Path.home() / ".config/hyde/state.json")
    parser.add_argument("--themes-dir", type=Path, default=Path.home() / ".config/hyde/themes")
    parser.add_argument("--theme", type=str, default=None, help="Override theme name")
    parser.add_argument("--theme-dir", type=Path, default=None, help="Override theme directory")
    parser.add_argument("--wallpaper", type=Path, default=None, help="Override wallpaper path")
    parser.add_argument("--mode", type=str, default=None, help="Wallbash mode: 0/theme, 1/auto, 2/dark, 3/light")
    parser.add_argument("--output-root", type=Path, default=None, help="Write all outputs under this root (dry-run/test)")
    parser.add_argument("--no-reload", action="store_true", help="Skip Hyprland/Qt reload signals")
    parser.add_argument("--no-gsettings", action="store_true", help="Skip gsettings updates")
    parser.add_argument("--hypr-reload", action="store_true", help="Force hyprctl reload")
    parser.add_argument("--print-summary", action="store_true", help="Print JSON summary to stdout")
    args = parser.parse_args(argv)

    state: dict[str, Any] = {}
    if args.state.is_file():
        try:
            state = json.loads(args.state.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            state = {}

    theme_name = args.theme or str(state.get("theme", "")).strip() or "Catppuccin Mocha"
    theme_dir = args.theme_dir or (args.themes_dir / theme_name)
    mode = normalize_mode(args.mode if args.mode is not None else state.get("wallbash_mode", 0))

    wallpaper_raw = args.wallpaper
    if wallpaper_raw is None:
        wp_str = str(state.get("wallpaper", "")).strip()
        if wp_str:
            wallpaper_raw = Path(wp_str).expanduser()
    if wallpaper_raw is None or not wallpaper_raw.is_file():
        wall_set = theme_dir / "wall.set"
        if wall_set.exists():
            wallpaper_raw = wall_set.resolve()
        else:
            wp_dir = theme_dir / "wallpapers"
            search_dir = wp_dir if wp_dir.is_dir() else theme_dir
            if search_dir.is_dir():
                for ext in ("*.png", "*.jpg", "*.jpeg", "*.webp", "*.gif"):
                    matches = sorted(search_dir.glob(ext))
                    if matches:
                        wallpaper_raw = matches[0]
                        break

    # 1. Parse HyDE theme files
    hypr_cfg, meta, accent_hints = parse_hypr_theme(theme_dir)
    waybar_raw = parse_waybar_theme(theme_dir)
    rofi_raw = parse_rofi_theme(theme_dir)
    dcol_raw = parse_dcol_file(theme_dir)
    kde_raw = parse_kde_theme(theme_dir)

    # 2. Synthesize palette according to Wallbash mode
    use_static = mode == 0
    is_light = False
    palette: dict[str, RGB]

    if mode in (1, 2, 3) and wallpaper_raw is not None and wallpaper_raw.is_file():
        wb = extract_wallbash_colors(wallpaper_raw, mode)
        is_light = wb["is_light"]
        palette = build_m3_palette(
            is_light=is_light,
            primary_seed=wb["primary"],
            secondary_seed=wb["secondary"],
            tertiary_seed=wb["tertiary"],
            surface_seed=wb["surface_seed"],
            preserve_static_surface=False,
            is_mono=wb["is_mono"],
        )
    else:
        static_info = resolve_static_seeds(meta, waybar_raw, rofi_raw, dcol_raw, kde_raw, accent_hints)
        if static_info["has_static"]:
            is_light = static_info["is_light"]
            # If user forced mode 2/3 without a wallpaper, still honor dark/light override
            if mode == 2:
                is_light = False
            elif mode == 3:
                is_light = True
            palette = build_m3_palette(
                is_light=is_light,
                primary_seed=static_info["primary_seed"] or (122, 162, 247),
                secondary_seed=static_info["secondary_seed"],
                tertiary_seed=static_info["tertiary_seed"],
                surface_seed=static_info["surface_seed"],
                text_seed=static_info["text_seed"],
                preserve_static_surface=(mode == 0),
                is_mono=False,
            )
        elif wallpaper_raw is not None and wallpaper_raw.is_file():
            wb = extract_wallbash_colors(wallpaper_raw, 1 if mode == 0 else mode)
            is_light = wb["is_light"]
            palette = build_m3_palette(
                is_light=is_light,
                primary_seed=wb["primary"],
                secondary_seed=wb["secondary"],
                tertiary_seed=wb["tertiary"],
                surface_seed=wb["surface_seed"],
                preserve_static_surface=False,
                is_mono=wb["is_mono"],
            )
            use_static = False
        else:
            # Ultimate clean fallback (TokyoNight-like dark or light)
            is_light = mode == 3
            palette = build_m3_palette(
                is_light=is_light,
                primary_seed=(122, 162, 247),
                secondary_seed=(187, 154, 247),
                tertiary_seed=(158, 206, 106),
                surface_seed=(240, 242, 248) if is_light else (26, 27, 38),
                preserve_static_surface=False,
            )

    # 3. Determine output paths
    if args.output_root is not None:
        cfg_root = args.output_root / "config"
        cache_root = args.output_root / "cache"
        skip_reload = True
        skip_gsettings = True
    else:
        cfg_root = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
        cache_root = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        skip_reload = args.no_reload
        skip_gsettings = args.no_gsettings

    out_matugen = cache_root / "quickshell/matugen.json"
    out_current_theme = cache_root / "current_theme"
    out_rofi = cfg_root / "rofi/theme.rasi"
    out_hypr_lua = cfg_root / "hypr/hyde-theme-active.lua"
    out_gtk3 = cfg_root / "gtk-3.0/colors.css"
    out_gtk4 = cfg_root / "gtk-4.0/colors.css"
    out_qt6ct_colors = cfg_root / "qt6ct/colors/lucid.conf"
    qt6ct_conf = cfg_root / "qt6ct/qt6ct.conf"

    # 4. Atomic writes
    mode_labels = {0: "theme", 1: "wallbash-auto", 2: "wallbash-dark", 3: "wallbash-light"}
    atomic_write(out_matugen, render_matugen_json(palette))
    atomic_write(out_current_theme, f"{theme_name} ({mode_labels[mode]})\n")
    atomic_write(out_rofi, render_rofi_theme(palette, rofi_raw, use_static))
    hypr_changed = atomic_write(out_hypr_lua, render_hypr_lua(hypr_cfg, palette, dynamic_borders=(not use_static)))
    gtk_css = render_gtk_colors_css(palette)
    atomic_write(out_gtk3, gtk_css)
    atomic_write(out_gtk4, gtk_css)
    atomic_write(out_qt6ct_colors, render_qt6ct_colors_conf(palette))

    # 5. Safe gsettings & UI reloads
    if not skip_gsettings:
        apply_safe_gsettings(is_light, meta)
    if not skip_reload:
        trigger_reloads(qt6ct_conf, hypr_changed, args.hypr_reload)

    if args.print_summary:
        summary = {
            "theme": theme_name,
            "mode": mode,
            "mode_label": mode_labels[mode],
            "polarity": "light" if is_light else "dark",
            "surface_tone": round(tone_of(palette["surface"]), 2),
            "primary": rgb_to_hex(palette["primary"]),
            "surface": rgb_to_hex(palette["surface"]),
            "on_surface": rgb_to_hex(palette["on_surface"]),
            "contrast_on_surface": round(contrast_ratio(palette["on_surface"], palette["surface"]), 2),
            "contrast_on_primary": round(contrast_ratio(palette["on_primary"], palette["primary"]), 2),
            "outputs": {
                "matugen": str(out_matugen),
                "rofi": str(out_rofi),
                "hypr_lua": str(out_hypr_lua),
                "gtk3": str(out_gtk3),
                "gtk4": str(out_gtk4),
                "qt6ct": str(out_qt6ct_colors),
            },
        }
        print(json.dumps(summary, indent=2))

    return 0


if __name__ == "__main__":
    sys.exit(main())
