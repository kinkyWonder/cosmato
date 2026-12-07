# Touch button icons for RoomLink, original line art, CC0. 64x64 viewBox, white
# strokes on transparent so the game tints them.
import os, sys
OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
S = 'fill="none" stroke="#ffffff" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'
F = 'fill="#ffffff"'
def svg(name, body):
    open(os.path.join(OUT, name + '.svg'), 'w').write(
        '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">' + body + '</svg>\n')
# pistol in profile (fire)
svg('fire', f'<path {F} d="M8 20h40l4 -3h4v12h-6l-2 2H30l-2 3v16a3 3 0 0 1 -3 3h-8a3 3 0 0 1 -3 -3l3 -18H8z"/>'
            f'<path {S} stroke-width="3" d="M30 34q2 6 -3 7"/>')
# dynamite bundle with spark (throw)
svg('throw', f'<g transform="rotate(-25 32 36)"><rect {F} x="12" y="26" width="34" height="8" rx="4"/><rect {F} x="12" y="36" width="34" height="8" rx="4"/>'
             f'<rect {F} x="12" y="46" width="34" height="8" rx="4"/></g><path {S} stroke-width="3.5" d="M44 22q6 -8 10 -10"/>'
             f'<circle {F} cx="56" cy="10" r="4"/><path {S} stroke-width="2.5" d="M56 2v3M62 10h-3M60.5 4.5l-2 2"/>')
svg('action', f'<circle {S} cx="32" cy="32" r="14"/><circle {F} cx="32" cy="32" r="5"/>')
# crosshair (aim)
svg('aim', f'<circle {S} cx="32" cy="32" r="18"/><path {S} d="M32 4v14M32 46v14M4 32h14M46 32h14"/><circle {F} cx="32" cy="32" r="3"/>')
# reload: magazine with circular arrow
svg('reload', f'<path {S} d="M50 30a18 18 0 1 1 -6 -13"/><path {F} d="M48 6l2 14l-14 -2z"/><path {F} d="M27 25h10l1 16h-12z"/>')
# jump: arrow up over ground line
svg('jump', f'<path {S} d="M32 46V12M18 26l14 -14l14 14"/><path {S} d="M10 56h44"/>')
# pickup: open hand with arrow up
svg('pickup', f'<path {S} d="M32 30V6M22 16l10 -10l10 10"/><path {S} d="M12 38q0 -4 4 -4h8l6 6h10q4 0 4 4M8 58h30l16 -10q4 -4 0 -6l-10 4"/>')
# drop: arrow down onto ground
svg('drop', f'<path {S} d="M32 6v32M20 26l12 12l12 -12"/><path {S} d="M10 52h44"/><path {S} stroke-width="3" d="M18 58h28"/>')
# crouch: crouched figure
svg('crouch', f'<circle {F} cx="30" cy="12" r="6"/><path {S} d="M30 20l-4 16l12 2l2 16M26 36l-10 6l2 12M28 26l12 2"/>')
# sprint: running figure
svg('sprint', f'<circle {F} cx="40" cy="9" r="6"/><path {S} d="M36 18l-8 16l10 6l-2 16M28 34l-12 4l-4 10M33 22l12 6l8 -4M33 22l-12 2l-6 8"/>')
# pause
svg('pause', f'<rect {F} x="17" y="13" width="10" height="38" rx="3"/><rect {F} x="37" y="13" width="10" height="38" rx="3"/>')
# chat bubble / close
svg('chat', f'<path {S} d="M10 14h44v28H30l-12 10v-10h-8z"/><circle {F} cx="22" cy="28" r="3"/><circle {F} cx="32" cy="28" r="3"/><circle {F} cx="42" cy="28" r="3"/>')
svg('close', f'<path {S} stroke-width="6" d="M16 16l32 32M48 16l-32 32"/>')
# third-person view: camera behind a figure
svg('view', f'<circle {F} cx="40" cy="14" r="6"/><path {S} d="M40 22v18M40 40l-6 16M40 40l6 16M32 28h16"/>'
            f'<rect {F} x="4" y="34" width="18" height="13" rx="3"/><path {F} d="M22 37l7 -4v15l-7 -4z"/>')
# body status: torso silhouette with a cross
svg('body', f'<circle {F} cx="32" cy="10" r="7"/><path {F} d="M20 20h24l4 18h-6l-2 -8v30h-7V44h-2v16h-7V30l-2 8h-6z"/>')
# launcher: pilot helmet with visor on dark rounded square
open(os.path.join(OUT, '..', 'launcher.svg'), 'w').write(
'''<svg xmlns="http://www.w3.org/2000/svg" width="432" height="432" viewBox="0 0 432 432">
<rect width="432" height="432" rx="96" fill="#272b2e"/>
<circle cx="216" cy="206" r="128" fill="#cf7e49"/>
<ellipse cx="216" cy="222" rx="104" ry="58" fill="#24272d"/>
<ellipse cx="180" cy="206" rx="34" ry="12" fill="#a7bdb7" opacity="0.55"/>
<rect x="120" y="330" width="192" height="34" rx="17" fill="#a7bdb7"/>
</svg>
''')
print('ok')
