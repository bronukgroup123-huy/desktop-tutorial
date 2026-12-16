"""Кіт хатинки (PROD-004): ролики з генератора відео (зелений фон) → спрайти для застосунку.

Вхід — каталог із шістьма роликами власника (камера нерухома, кіт по центру, суцільний зелений фон):
  walk.mp4  — крок на місці (по колу)          sit.mp4   — іде, сідає
  wash.mp4  — сидить, вмивається (по колу)     lie.mp4   — сидить → лягає, засинає, спить
  wake.mp4  — спить → прокидається, встає, іде meow.mp4  — іде, зупиняється, нявкає, іде далі
Перший кадр кожного ролика — останній попереднього (ключові пози: «іде», «сидить», «спить»).

  python3 tool/art/cat_sprites.py <каталог із роликами> <робочий каталог>

Що робить:
  1. вирізає кота з зеленого фону: місцевий відтінок фону (тьмяніші краї кадру), лише область кота,
     колір країв — із сусідньої шерсті (без зеленої чи рожевої облямівки);
  2. зводить ролики до одного масштабу: стики за спільною позою (генератор міняє розмір на кілька %),
     усередині ролика масштаб переходить плавно;
  3. ходьба — «лапи на підлозі»: кіт рухається рівно на відстань, яку проходить лапа на землі
     (оптичний потік), повільні ролики ходьби програються швидше (до ×2.1), щоб збігтися з кроком;
  4. пише assets/cat/<кліп>.webp (анімований WebP, тривалість кожного кадру) і
     lib/features/cat/cat_clips.g.dart (розмір полотна, зсув, рух кожного кадру).

Одиниці — пікселі ролика кроку («ref»); лінія підлоги — низ лап у кроці.
Потрібні: ffmpeg, Python 3 з numpy, opencv-python, Pillow.
"""
import glob, json, os, subprocess, sys
import numpy as np, cv2
from PIL import Image

NAMES = ['walk', 'sit', 'wash', 'lie', 'wake', 'meow']
OUT_FPS = 24          # частота розкладу; спокійні сцени — кожен 2-й крок (12 кадрів/с)
EXPORT_SCALE = 0.6    # пікселів спрайта на 1 ref-піксель
QUALITY = 70


# ─── 1. вирізання ───────────────────────────────────────────────────────────────
def _blur(x, r):
    return cv2.GaussianBlur(x.astype(np.float32), (0, 0), r)


def key(rgb):
    a = rgb.astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    spill = g - np.maximum(r, b)
    h, w = spill.shape
    sure = (spill > 25).astype(np.float32)
    sc = 0.125
    sm = cv2.resize(sure, (int(w * sc), int(h * sc)), interpolation=cv2.INTER_AREA)
    ss = cv2.resize(spill * sure, (int(w * sc), int(h * sc)), interpolation=cv2.INTER_AREA)
    bg = cv2.resize(_blur(ss, 6) / (_blur(sm, 6) + 1e-4), (w, h), interpolation=cv2.INTER_LINEAR)
    bg = np.maximum(bg, 30)
    alpha = np.clip(bg - spill, 0, None) / bg
    alpha = np.clip((alpha - 0.30) / 0.62, 0, 1)
    m = (alpha > 0.5).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(m, 8)
    if n > 1:
        big = 1 + np.argmax(st[1:, cv2.CC_STAT_AREA])
        alpha *= cv2.dilate((lab == big).astype(np.uint8), np.ones((9, 9), np.uint8))
    alpha = _blur(cv2.erode((alpha * 255).astype(np.uint8), np.ones((3, 3), np.uint8)).astype(np.float32), 0.6) / 255
    inner = ((spill < 0) & (alpha > 0.98)).astype(np.float32)
    wgt = _blur(inner, 3) + 1e-4
    fill = np.dstack([_blur(a[..., i] * inner, 3) / wgt for i in range(3)])
    t = np.clip((1 - alpha) * 1.6 + (spill > 0) * 0.6, 0, 1)[..., None]
    t = np.where(wgt[..., None] > 0.02, t, 0)
    col = a * (1 - t) + fill * t
    col[..., 1] = np.minimum(col[..., 1], np.maximum(col[..., 0], col[..., 2]))
    out = np.dstack([np.clip(col, 0, 255), alpha * 255]).astype(np.uint8)
    out[alpha < 0.02] = 0
    return out


def extract(src_dir, work):
    meta = {}
    for name in NAMES:
        d = os.path.join(work, name)
        os.makedirs(d, exist_ok=True)
        src = os.path.join(src_dir, name + '.mp4')
        fps = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v', '-show_entries', 'stream=r_frame_rate',
                              '-of', 'csv=p=0', src], capture_output=True, text=True, check=True).stdout.strip()
        num, den = fps.split('/')
        if not glob.glob(os.path.join(d, 'f_*.png')):
            subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', src, '-vsync', '0', os.path.join(d, 'f_%03d.png')], check=True)
        frames = sorted(glob.glob(os.path.join(d, 'f_*.png')))
        boxes = []
        for i, f in enumerate(frames):
            kp = os.path.join(d, f'k_{i:03d}.png')
            if not os.path.exists(kp):
                Image.fromarray(key(np.array(Image.open(f).convert('RGB'))), 'RGBA').save(kp, compress_level=1)
            al = np.asarray(Image.open(kp))[..., 3] > 128
            ys, xs = np.where(al)
            boxes.append([int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())])
        meta[name] = {'n': len(frames), 'fps': float(num) / float(den), 'boxes': boxes}
        print('key', name, len(frames), flush=True)
    return meta


# ─── 2. масштаб і стики ─────────────────────────────────────────────────────────
def mask(work, name, i):
    return np.asarray(Image.open(os.path.join(work, name, f'k_{i:03d}.png')))[..., 3].astype(np.float32) / 255


def _bbox(m):
    ys, xs = np.where(m > 0.5)
    return xs.min(), ys.min(), xs.max(), ys.max()


def _warp(m, s, dx, dy, W, H):
    return cv2.warpAffine(m, np.float32([[s, 0, dx], [0, s, dy]]), (W, H), flags=cv2.INTER_LINEAR)


def align(mA, mB):
    """B → A: x_A = s·x_B + dx (пошук найкращого накладання масок)."""
    H, W = mA.shape
    a0, a1, a2, a3 = _bbox(mA)
    b0, b1, b2, b3 = _bbox(mB)
    s0 = ((a3 - a1) / (b3 - b1) + (a2 - a0) / (b2 - b0)) / 2
    sc = 0.25
    A = cv2.resize(mA, None, fx=sc, fy=sc, interpolation=cv2.INTER_AREA)

    def err(s, dx, dy):
        return np.abs(cv2.resize(_warp(mB, s, dx, dy, W, H), None, fx=sc, fy=sc, interpolation=cv2.INTER_AREA) - A).mean()

    best = None
    for s in s0 * np.linspace(0.96, 1.04, 17):
        dx0, dy0 = (a0 + a2) / 2 - s * (b0 + b2) / 2, a3 - s * b3
        for ddx in range(-24, 25, 4):
            for ddy in range(-12, 13, 3):
                e = err(s, dx0 + ddx, dy0 + ddy)
                if best is None or e < best[0]:
                    best = (e, s, dx0 + ddx, dy0 + ddy)
    for _ in range(2):
        e, s, dx, dy = best
        for s2 in s * np.linspace(0.99, 1.01, 5):
            for dx2 in np.arange(dx - 3, dx + 3.1, 1.5):
                for dy2 in np.arange(dy - 3, dy + 3.1, 1.5):
                    ee = err(s2, dx2, dy2)
                    if ee < best[0]:
                        best = (ee, s2, dx2, dy2)
    e, s, dx, dy = best
    return {'s': float(s), 'dx': float(dx), 'dy': float(dy), 'err': float(e)}


def compose(T1, T2):
    return {'s': T1['s'] * T2['s'], 'dx': T1['s'] * T2['dx'] + T1['dx'], 'dy': T1['s'] * T2['dy'] + T1['dy']}


def walk_loop(work, meta):
    """Найкраще коло кроку: кадри a..a+p-1, де кадр a+p повторює a."""
    n = meta['walk']['n']
    G = [np.asarray(Image.open(os.path.join(work, 'walk', f'f_{i + 1:03d}.png')).convert('RGB').resize((214, 120)), np.float32)
         for i in range(n)]
    best = min((np.abs(G[s + p] - G[s]).mean() + 0.5 * np.abs(G[s + p - 1] - G[s - 1]).mean(), s, p)
               for s in range(10, n - 30) for p in range(24, 44) if s + p < n)
    return best[1], best[2]


def transforms(work, meta, loop0):
    n = {k: v['n'] for k, v in meta.items()}
    key0 = mask(work, 'walk', loop0)
    T = {'walk': {'s': 1.0, 'dx': 0.0, 'dy': 0.0}}
    T['sit'] = align(key0, mask(work, 'sit', 0))
    sit_end = mask(work, 'sit', n['sit'] - 1)
    T['wash'] = compose(T['sit'], align(sit_end, mask(work, 'wash', 0)))
    T['lie'] = compose(T['sit'], align(sit_end, mask(work, 'lie', 0)))
    T['wake'] = compose(T['lie'], align(mask(work, 'lie', n['lie'] - 1), mask(work, 'wake', 0)))
    T['wake_end'] = align(key0, mask(work, 'wake', n['wake'] - 1))
    T['meow'] = align(key0, mask(work, 'meow', 0))
    T['meow_end'] = align(key0, mask(work, 'meow', n['meow'] - 1))
    for k, v in T.items():
        print('align', k, {a: round(b, 3) for a, b in v.items()}, flush=True)
    return T


# ─── 3. рух лап по підлозі ──────────────────────────────────────────────────────
def ground_speed(work, meta, name):
    """Швидкість лапи, що стоїть на підлозі (пікселів ролика за кадр): потік у смузі під котом,
    лише пікселі з малим вертикальним рухом; 10-й перцентиль руху назад."""
    fs = sorted(glob.glob(os.path.join(work, name, 'f_*.png')))
    boxes = meta[name]['boxes']
    sp = []
    prev = cv2.cvtColor(cv2.imread(fs[0]), cv2.COLOR_BGR2GRAY)
    for i in range(1, len(fs)):
        cur = cv2.cvtColor(cv2.imread(fs[i]), cv2.COLOR_BGR2GRAY)
        fl = cv2.calcOpticalFlowFarneback(prev, cur, None, 0.5, 3, 15, 3, 5, 1.2, 0)
        al = np.asarray(Image.open(os.path.join(work, name, f'k_{i - 1:03d}.png')))[..., 3] > 200
        x0, y0, x1, y1 = boxes[i - 1]
        band = slice(int(y1 - 0.10 * (y1 - y0)), int(y1) + 1)
        fx, fy = fl[band, :, 0][al[band]], fl[band, :, 1][al[band]]
        planted = fx[np.abs(fy) < 1.0]
        sp.append(float(max(0.0, -np.percentile(planted, 10))) if planted.size > 50 else 0.0)
        prev = cur
    sp.append(sp[-1])
    return sp


def smooth(x, w=6):
    x = np.asarray(x, float)
    return np.convolve(np.pad(x, (w // 2, w - w // 2 - 1), mode='edge'), np.ones(w) / w, mode='valid')


def stop_index(sp, start=0, thr=0.8):
    s = smooth(sp, 4)
    i = start
    while i < len(s) and s[i] > thr:
        i += 1
    return i


def go_index(sp, start, thr=2.5, hold=20):
    """Початок справжньої ходьби: швидкість тримається понад поріг [hold] кадрів поспіль
    (не хвіст, що мете підлогою, поки кіт встає)."""
    s = smooth(sp, 8)
    for i in range(start, len(s) - hold):
        if (s[i:i + hold] > thr).all():
            return i
    return len(s) - 1


# ─── 4. розклад кліпів ──────────────────────────────────────────────────────────
class Program:
    """Кадри кліпу: (кліп, кадр, перетворення, рух у ref за крок, тривалість мс)."""

    def __init__(self):
        self.steps = []

    def time(self, name, a, b, fps, T, step=2, interp=None):
        t = 0.0
        while a + t * fps / OUT_FPS <= b:
            i = int(a + t * fps / OUT_FPS)
            self.steps.append([name, i, interp(i) if interp else T, 0.0, step * 1000 / OUT_FPS])
            t += step

    def walking(self, name, a, b, sp, V, T, interp=None, rmax=2.1):
        sm = smooth(sp, 6)
        p = float(a)
        while p < b:
            i = int(p)
            t = interp(i) if interp else T
            rate = min(rmax, max(1.0, V / (max(sm[i], 1e-3) * t['s'])))
            q = min(p + rate, b)
            j0, j1 = int(p), int(q)
            d = sum(sm[j] for j in range(j0, j1)) - sm[j0] * (p - j0) + (sm[j1] * (q - j1) if j1 < len(sm) else 0)
            self.steps.append([name, i, t, float(d * t['s']), 1000 / OUT_FPS])
            p = q


def lerp(A, B, a, b):
    def f(i):
        t = 0.0 if i <= a else 1.0 if i >= b else (i - a) / (b - a)
        return {k: A[k] * (1 - t) + B[k] * t for k in ('s', 'dx', 'dy')}
    return f


def programs(work, meta, T, loop0, loop_n):
    n = {k: v['n'] for k, v in meta.items()}
    fps = {k: v['fps'] for k, v in meta.items()}
    sp = {k: ground_speed(work, meta, k) for k in ('walk', 'sit', 'wake', 'meow')}
    V = float(sum(smooth(sp['walk'], 6)[loop0:loop0 + loop_n]) / loop_n)
    P = {}
    # крок по колу — усі кадри, рух — лапа на підлозі
    w = Program()
    sm = smooth(sp['walk'], 6)
    Dc = float(sum(sm[loop0:loop0 + loop_n]))
    for j in range(loop_n):
        w.steps.append(['walk', loop0 + j, T['walk'], float(sm[loop0 + j]) * V * loop_n / Dc, 1000 / OUT_FPS])
    P['walk'] = w
    # іде → сідає
    p = Program()
    st = stop_index(sp['sit'])
    p.walking('sit', 0, st, sp['sit'], V, T['sit'])
    p.time('sit', st, n['sit'] - 1, fps['sit'], T['sit'])
    P['sit'] = p
    # вмивається (по колу)
    p = Program()
    p.time('wash', 0, n['wash'] - 2, fps['wash'], T['wash'])
    P['wash'] = p
    # лягає й засинає; сон по колу — найкращий відрізок наприкінці
    lie_n = n['lie']
    M = {i: np.asarray(Image.open(os.path.join(work, 'lie', f'k_{i:03d}.png')).convert('RGBA').resize((160, 90)), np.float32)
         for i in range(int(lie_n * 0.55), lie_n)}
    _, s0, s1 = min((np.abs(M[a] - M[b]).mean(), a, b) for a in M for b in M if b - a >= int(2 * fps['lie']))
    p = Program()
    p.time('lie', 0, s0 - 1, fps['lie'], T['lie'])
    P['lie'] = p
    p = Program()
    p.time('lie', s0, s1 - 1, fps['lie'], T['lie'])
    P['sleep'] = p
    # ворушиться: розплющує очі й знову засинає
    p = Program()
    stir_n = int(0.75 * fps['wake'])
    p.time('wake', 0, stir_n, fps['wake'], T['wake'])
    p.steps += [list(x) for x in reversed(p.steps[1:-1])]
    P['stir'] = p
    # прокидається, встає, іде; масштаб — плавно лише під час ходьби (без «польоту» на місці)
    p = Program()
    go = go_index(sp['wake'], int(n['wake'] * 0.4))
    f = lerp(T['wake'], T['wake_end'], go, n['wake'] - 1)
    p.time('wake', 0, go - 1, fps['wake'], None, interp=f)
    p.walking('wake', go, n['wake'] - 1, sp['wake'], V, None, interp=f)
    P['wake'] = p
    # іде → зупиняється, нявкає → іде
    p = Program()
    st = stop_index(sp['meow'])
    go = go_index(sp['meow'], st, thr=2.5, hold=12)
    f = lerp(T['meow'], T['meow_end'], st, go)
    p.walking('meow', 0, st, sp['meow'], V, None, interp=f)
    p.time('meow', st, go - 1, fps['meow'], None, interp=f)
    p.walking('meow', go, n['meow'] - 1, sp['meow'], V, None, interp=f)
    P['meow'] = p
    print('walk speed', round(V, 2), 'ref px per', round(1000 / OUT_FPS), 'ms', flush=True)
    return P, V


# ─── 5. експорт ─────────────────────────────────────────────────────────────────
FEET = None


def export(work, meta, P, V, assets, dart):
    os.makedirs(assets, exist_ok=True)
    feet = max(b[3] for b in meta['walk']['boxes'])
    clips = {}
    sleep_box = None
    for name, prog in P.items():
        # полотно кліпу — об'єднання рамок усіх кадрів у ref
        rects = []
        for clip, i, t, _, _ in prog.steps:
            x0, y0, x1, y1 = meta[clip]['boxes'][i]
            rects.append((t['s'] * x0 + t['dx'], t['s'] * y0 + t['dy'], t['s'] * (x1 + 1) + t['dx'], t['s'] * (y1 + 1) + t['dy']))
        cx0 = np.floor(min(r[0] for r in rects)) - 2
        cy0 = np.floor(min(r[1] for r in rects)) - 2
        cx1 = np.ceil(max(r[2] for r in rects)) + 2
        cy1 = np.ceil(max(r[3] for r in rects)) + 2
        W, H = int(round((cx1 - cx0) * EXPORT_SCALE)), int(round((cy1 - cy0) * EXPORT_SCALE))
        frames, durs, moves = [], [], []
        for clip, i, t, dx, ms in prog.steps:
            im = np.asarray(Image.open(os.path.join(work, clip, f'k_{i:03d}.png')), np.float32)
            s = t['s'] * EXPORT_SCALE
            M = np.float32([[s, 0, (t['dx'] - cx0) * EXPORT_SCALE], [0, s, (t['dy'] - cy0) * EXPORT_SCALE]])
            # premultiplied → warp → unpremultiply (без темних країв)
            pm = im.copy()
            pm[..., :3] *= pm[..., 3:4] / 255
            wp = cv2.warpAffine(pm, M, (W, H), flags=cv2.INTER_AREA if s < 1 else cv2.INTER_LINEAR)
            a = np.maximum(wp[..., 3:4], 1e-3)
            rgb = np.where(wp[..., 3:4] > 0.5, wp[..., :3] * 255 / a, 0)
            frames.append(Image.fromarray(np.dstack([np.clip(rgb, 0, 255), np.clip(wp[..., 3:4], 0, 255)]).astype(np.uint8), 'RGBA'))
            durs.append(int(round(ms)))
            moves.append(round(dx, 2))
        out = os.path.join(assets, name + '.webp')
        frames[0].save(out, 'WEBP', save_all=True, append_images=frames[1:], duration=durs, loop=0, quality=QUALITY,
                       method=6, minimize_size=True, allow_mixed=True)
        clips[name] = {'left': float(cx0), 'top': float(cy0 - feet), 'width': float(cx1 - cx0), 'height': float(cy1 - cy0),
                       'frames': len(frames), 'move': moves, 'ms': durs}
        if name == 'sleep':
            clip, i, t, _, _ = prog.steps[0]
            x0, y0, x1, y1 = meta[clip]['boxes'][i]
            sleep_box = (t['s'] * x0 + t['dx'], t['s'] * (x1 + 1) + t['dx'])
        print('export', name, (W, H), len(frames), 'frames', os.path.getsize(out) // 1024, 'KB', flush=True)
    with open(dart, 'w') as f:
        f.write('// Згенеровано tool/art/cat_sprites.py — не редагувати вручну.\n')
        f.write('// Одиниці — пікселі ролика кроку («ref»): left/top — полотно кліпу відносно точки кота на підлозі\n')
        f.write('// (x — точка руху, y = 0 — лінія підлоги); move — на скільки кіт іде вперед за кадр.\n\n')
        f.write('// ignore_for_file: lines_longer_than_80_chars\n\n')
        f.write("import 'cat_clip.dart';\n\n")
        f.write(f'/// Швидкість кроку, ref-пікселів за секунду.\nconst kCatWalkSpeed = {V * OUT_FPS:.1f};\n\n')
        f.write(f'/// Сплячий кіт (видима частина) — від і до, ref відносно точки кота.\nconst kCatSleepSpan = ({sleep_box[0]:.1f}, {sleep_box[1]:.1f});\n\n')
        f.write('const kCatClips = <CatClipId, CatClip>{\n')
        for name, c in clips.items():
            f.write(f"  CatClipId.{name}: CatClip(\n    asset: 'assets/cat/{name}.webp',\n")
            f.write(f"    left: {c['left']:.1f},\n    top: {c['top']:.1f},\n    width: {c['width']:.1f},\n    height: {c['height']:.1f},\n")
            f.write(f"    ms: [{', '.join(str(x) for x in c['ms'])}],\n")
            f.write(f"    move: [{', '.join(f'{x:g}' for x in c['move'])}],\n  ),\n")
        f.write('};\n')


def main():
    src, work = sys.argv[1], sys.argv[2]
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    meta = extract(src, work)
    loop0, loop_n = walk_loop(work, meta)
    print('walk loop', loop0, loop_n, flush=True)
    T = transforms(work, meta, loop0)
    P, V = programs(work, meta, T, loop0, loop_n)
    export(work, meta, P, V, os.path.join(root, 'assets', 'cat'), os.path.join(root, 'lib', 'features', 'cat', 'cat_clips.g.dart'))


if __name__ == '__main__':
    main()
