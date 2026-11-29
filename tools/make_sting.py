"""Genera la cortinilla de metales de emblema.shader como WAV, sintetizada desde cero.

Pieza original al estilo de las cortinillas de TV de los 60 (no copia ninguna). Tiempos para la
duración estándar de 2 s; con otra duración todo se escala igual (en % de la transición):

  0.00–0.70 s  trombón: rip por la serie armónica de Si♭1 (Si♭2 Fa3 Si♭3 Re4 Fa4 La♭4 Si♭4),
               ligado con los labios: la nota se queda en cada armónico y resbala al siguiente.
  0.70–1.30 s  trompeta: escala cromática descendente La5 → La4.
  1.30–1.80 s  trompeta: escala cromática ascendente Si♭4 → Si♭5 (remata medio tono arriba).
  1.80–2.00 s  golpe final: trompeta en Si♭5 y trombón en Si♭3, con cola de reverberación.

Síntesis aditiva de metal: armónicos cuyo brillo sube con la intensidad (como un metal real),
formante del instrumento, ataque con la nota entrando un poco baja, aire en el ataque y una sala
corta. Solo usa numpy.

Encaja con la transición: el trombón sube mientras la escena se acerca y empieza a girar, la
trompeta baja en el giro más rápido (el cambio de escena cae a la mitad), sube mientras frena y
el golpe final llega cuando la escena nueva vuelve a su tamaño (90 %).

Uso: python tools/make_sting.py [salida.wav] [--seconds 2.0]
     (--seconds = duración de la transición en OBS)
"""
import argparse, os, wave
import numpy as np

_ap = argparse.ArgumentParser()
_ap.add_argument("out", nargs="?", default="sounds/emblema-metales.wav")
_ap.add_argument("--seconds", type=float, default=2.0, help="duración de la transición")
ARGS = _ap.parse_args()

SR = 48000
DUR = ARGS.seconds
K = DUR / 2.0   # los tiempos de abajo están escritos para 2 s
N = int(SR * DUR)
t_all = np.arange(N) / SR
rng = np.random.default_rng(36)


def hz(semis_from_a4):
    return 440.0 * 2.0 ** (semis_from_a4 / 12.0)


def smoothstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


def brass(freq, amp, formant_hz, formant_q, max_h=40):
    """Voz de metal: freq y amp son arreglos por muestra. El brillo depende de amp."""
    phase = 2 * np.pi * np.cumsum(freq) / SR
    bright = 0.45 + 0.5 * np.clip(amp, 0, 1)          # más fuerte = más armónicos
    out = np.zeros_like(freq)
    for n in range(1, max_h + 1):
        fn = freq * n
        alive = fn < SR * 0.45
        if not alive.any():
            break
        roll = bright ** (n - 1)
        # formante: realce alrededor de la "boca" del instrumento
        lf = np.log2(np.maximum(fn, 1) / formant_hz)
        form = 1.0 + 1.6 * np.exp(-(lf * formant_q) ** 2)
        out += np.where(alive, np.sin(n * phase) * roll * form / n ** 0.35, 0.0)
    return out * amp


def env_notes(onsets, durs, n_samples, attack=0.008, release=0.012, dip=0.35):
    """Envolvente de notas articuladas (lengua): sube en cada ataque y baja un poco entre notas."""
    e = np.zeros(n_samples)
    for on, d in zip(onsets, durs):
        a, b = int(on * SR), int((on + d) * SR)
        seg = np.arange(b - a) / SR
        up = smoothstep(seg / attack)
        down = 1.0 - (1.0 - dip) * smoothstep((seg - (d - release)) / release)
        e[a:b] = np.maximum(e[a:b], up * down)
    return e


def scoop(onsets, n_samples, cents=-35.0, settle=0.018):
    """Cada nota entra un poco baja y sube a su afinación (ataque de trompeta)."""
    c = np.zeros(n_samples)
    for on in onsets:
        a = int(on * SR)
        seg = np.arange(n_samples - a) / SR
        c[a:] = cents * np.exp(-seg / (settle / 3))
    return 2.0 ** (c / 1200.0)


def breath(env, center, width=0.6):
    """Aire en el ataque: ruido filtrado que sigue la subida de la envolvente."""
    noise = rng.standard_normal(len(env))
    spec = np.fft.rfft(noise)
    f = np.fft.rfftfreq(len(noise), 1 / SR)
    spec *= np.exp(-(np.log2(np.maximum(f, 1) / center) / width) ** 2)
    nb = np.fft.irfft(spec, len(noise))
    nb /= np.abs(nb).max() + 1e-9
    rise = np.clip(np.diff(env, prepend=0) * SR * 0.004, 0, 1)
    rise = np.convolve(rise, np.ones(240) / 240, mode="same")
    return nb * (0.05 * env + 0.5 * rise)


# ---------------------------------------------------------------- trombón: rip por armónicos
SIB1 = hz(-35)                       # Si♭1 ≈ 58.27 Hz
partials = [2, 3, 4, 5, 6, 7, 8]     # Si♭2 Fa3 Si♭3 Re4 Fa4 La♭4 (7.º armónico, bajito) Si♭4
rip_start, rip_end = 0.0, 0.70 * K
step = (rip_end - rip_start) / len(partials)
tb_f = np.full(N, SIB1 * partials[0])
for i in range(1, len(partials)):
    t0 = rip_start + i * step - step * 0.35          # resbala en el último 35 % de cada armónico
    lo, hi = np.log2(SIB1 * partials[i - 1]), np.log2(SIB1 * partials[i])
    k = smoothstep((t_all - t0) / (step * 0.35))
    tb_f = np.where(t_all >= t0, 2.0 ** (lo + (hi - lo) * k), tb_f)
tb_f *= 2.0 ** (2.0 * np.sin(2 * np.pi * 5.5 * t_all) / 1200)   # vida, no vibrato
tb_a = smoothstep(t_all / 0.03) * (0.55 + 0.45 * smoothstep((t_all - 0.05 * K) / (0.6 * K)))
tb_a *= 1.0 - smoothstep((t_all - 0.68 * K) / 0.06)                  # suelta al entrar la trompeta
# golpe final del trombón en Si♭3
stab_on = 1.80 * K
stab = smoothstep((t_all - stab_on) / 0.01) * np.exp(-np.maximum(t_all - stab_on, 0) / 0.18)
stab *= t_all >= stab_on
tb_f = np.where(t_all >= stab_on - 0.005, hz(-11), tb_f)          # Si♭3
tb_a = np.maximum(tb_a, 0.95 * stab)
trombone = brass(tb_f, tb_a, formant_hz=520, formant_q=1.2)
trombone += breath(tb_a, 700) * 0.6

# ---------------------------------------------------------------- trompeta: escalas cromáticas
desc = [hz(12 - i) for i in range(13)]            # La5 → La4
asc = [hz(1 + i) for i in range(13)]              # Si♭4 → Si♭5
notes, onsets, durs = [], [], []
for seq, t0, t1 in ((desc, 0.70 * K, 1.30 * K), (asc, 1.30 * K, 1.80 * K)):
    d = (t1 - t0) / len(seq)
    for i, f in enumerate(seq):
        notes.append(f); onsets.append(t0 + i * d); durs.append(d)
# nota final larga (dentro de los 2 s)
notes.append(hz(13)); onsets.append(stab_on); durs.append(DUR - stab_on)

tp_f = np.zeros(N)
for f, on, d in zip(notes, onsets, durs):
    a, b = int(on * SR), int(min(on + d, DUR) * SR)
    tp_f[a:b] = f
tp_f[: int(0.70 * K * SR)] = notes[0]
tp_f *= scoop(onsets, N)
tp_a = env_notes(onsets[:-1], durs[:-1], N, attack=0.006, release=0.010, dip=0.55) * 0.8
fin = int(stab_on * SR)
seg = np.arange(N - fin) / SR
tp_a[fin:] = smoothstep(seg / 0.008) * (0.6 + 0.4 * np.exp(-seg / 0.05)) * (1 - smoothstep((seg - (DUR - stab_on - 0.08)) / 0.08))
tp_a[: int(0.70 * K * SR)] = 0
trumpet = brass(tp_f, tp_a, formant_hz=1350, formant_q=1.0)
trumpet += breath(tp_a, 2200) * 0.5

# ---------------------------------------------------------------- mezcla y sala
dry_l = 0.85 * trombone + 0.75 * trumpet
dry_r = 0.75 * trombone + 0.85 * trumpet


def room(x, seed):
    r = np.random.default_rng(seed)
    n = int(0.9 * SR)
    ir = r.standard_normal(n) * np.exp(-np.arange(n) / SR / 0.22)
    ir[: int(0.012 * SR)] = 0                       # predelay
    wet = np.fft.irfft(np.fft.rfft(x, len(x) + n) * np.fft.rfft(ir, len(x) + n))[: len(x)]
    return wet / (np.abs(wet).max() + 1e-9)


mix_l = dry_l / np.abs(dry_l).max() + 0.22 * room(dry_l, 1)
mix_r = dry_r / np.abs(dry_r).max() + 0.22 * room(dry_r, 2)
st = np.stack([mix_l, mix_r], 1)
st *= 1 - smoothstep((t_all - (DUR - 0.03)) / 0.03)[:, None]   # sin clic al final
st *= 0.89 / np.abs(st).max()                                  # -1 dBFS

out = ARGS.out
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
with wave.open(out, "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes((st * 32767).astype("<i2").tobytes())
print(f"{out}: {DUR:.2f} s, {SR} Hz estéreo")
