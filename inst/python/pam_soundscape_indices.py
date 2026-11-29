#!/usr/bin/env python3
"""Compute pamline's soundscape indices (Stage 2b) for one batch of audio files.

pamline starts this script once per batch when `soundscape$engine` is "maad".
It gives the same numbers as pamline's R engine, which follows soundecology and
seewave: ACI comes from scikit-maad, applied to the spectrogram that
soundecology uses, in 5 s blocks; ADI, AEI, BI, NDSI, H and M are ports of the
soundecology / seewave formulas, because scikit-maad defines those differently
(for ADI and AEI it selects the rows of each frequency band differently).

Inputs
    --files    text file, one audio path per line (UTF-8); WAV or FLAC
Outputs
    --out      CSV, one row per window: input (the path as given), file_id,
               window_index, window_start_sec, window_end_sec, then one column
               per requested index
    --status   CSV, one row per input file: input, ok, message
Exit status
    0  the batch ran (individual files may still be marked not ok)
    2  nothing could be run (missing packages, bad arguments, ...)

Like the R engine, audio above 24 kHz is reduced to 24 kHz by keeping evenly
spaced samples (as tuneR::downsample), each window is split into sub-windows,
each sub-window is high-passed, and the window value is the mean over its
sub-windows. Only the first channel is used.
"""
import os

# One math thread per worker: with many workers, numpy's default of one thread
# per core makes the workers fight over the CPU.
for _var in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "MKL_NUM_THREADS"):
    os.environ.setdefault(_var, "1")

import argparse
import csv
import math
import sys
import time
import traceback
from functools import lru_cache

EXIT_OK = 0
EXIT_FATAL = 2
TARGET_RATE = 24000
MIN_WINDOW_SEC = 5          # a shorter last window is dropped (ACI needs 5 s, NDSI 1 s)
MAX_DURATION_SEC = 7 * 86400  # a header claiming more than a week of audio is corrupt
# output order matches pamline's R engine
INDEX_COLUMNS = [("ACI", "aci"), ("ADI", "adi"), ("AEve", "aeve"), ("Bio", "bio"),
                 ("H", "h"), ("M", "m"), ("NDSI", "ndsi")]


def build_parser():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--files", help="text file with one audio path per line")
    p.add_argument("--out", help="index CSV to write")
    p.add_argument("--status", help="per-file status CSV to write")
    p.add_argument("--window-sec", type=float, default=600, help="window length; 0 = whole file")
    p.add_argument("--sub-window-sec", type=float, default=60)
    p.add_argument("--low-stop-hz", type=float, default=500, help="high-pass cut-off; 0 = none")
    p.add_argument("--indices", default="ACI,ADI,AEve,Bio,H,M,NDSI")
    p.add_argument("--anthro", default="1000,2000", help="NDSI anthrophony band, Hz")
    p.add_argument("--bio", default="2000,11000", help="NDSI biophony band, Hz")
    p.add_argument("--bio-flim", default="2000,11000", help="Bioacoustic Index band, Hz")
    p.add_argument("--n-workers", type=int, default=1)
    p.add_argument("--check", action="store_true", help="only import the packages and report versions")
    return p


# ---------------------------------------------------------------- spectra

def _window(wl, kind):
    import numpy as np
    k = np.arange(wl)
    a = 0.5 if kind == "hanning" else 0.54                  # seewave hanning.w / hamming.w
    return a - (1 - a) * np.cos(2 * np.pi * k / (wl - 1))


def spectrogram(x, wl, kind="hanning"):
    """Amplitude spectrogram without overlap divided by its maximum (as seewave::spectro)."""
    import numpy as np
    n = (len(x) // wl) * wl
    frames = x[:n].reshape(-1, wl) * _window(wl, kind)
    z = 2 * np.abs(np.fft.rfft(frames, axis=1))[:, : wl // 2].T / wl
    return z / z.max()


@lru_cache(maxsize=16)
def _highpass_table(from_hz, sr, wl=1024, zoom=32):
    """Gain of seewave::ffilter's STFT high-pass (Hanning, wl) on a 1/zoom-bin grid."""
    import numpy as np
    win = _window(wl, "hanning")
    kern = np.abs(np.fft.fft(np.concatenate([win, np.zeros(wl * (zoom - 1))]))) ** 2
    f = math.ceil(wl * from_hz / sr)
    grid = np.arange(0, (f + 4) * zoom + 1) / zoom
    lost = np.zeros_like(grid)
    for k in range(-(f - 2), f - 1):
        lost += kern[np.round(np.abs(grid - k) * zoom).astype(np.int64)]
    return grid, np.maximum(0.0, 1 - lost / (wl * np.sum(win ** 2)))


def highpass(x, sr, from_hz, wl=1024):
    """Whole-signal FFT filter with the response of the old STFT high-pass."""
    import numpy as np
    n = len(x)
    spec = np.fft.rfft(x)
    freq = np.arange(len(spec)) * sr / n
    low = freq < from_hz + 5 * sr / wl
    grid, gain = _highpass_table(float(from_hz), float(sr), wl)
    spec[low] *= np.interp(freq[low] * wl / sr, grid, gain, left=0.0, right=1.0)
    return np.fft.irfft(spec, n)


# ---------------------------------------------------------------- indices

def aci(x, sr, j=5):
    """Acoustic Complexity Index: scikit-maad's ACI summed over j-second blocks."""
    from maad import features
    spec = spectrogram(x, 512, "hamming")
    duration = len(x) / sr
    no_j = int(math.floor(duration / j))
    per_j = int(math.floor(j / (duration / spec.shape[1])))
    if no_j < 1 or per_j < 2 or no_j * per_j > spec.shape[1]:
        return float("nan")
    return float(sum(features.acoustic_complexity_index(spec[:, k * per_j:(k + 1) * per_j])[2]
                     for k in range(no_j)))


def band_scores(spec_db, max_freq=10000, db_threshold=-50, freq_step=1000):
    """Share of cells above the threshold per band (soundecology, 10 Hz rows)."""
    import numpy as np
    out = []
    for f in range(0, int(max_freq), int(freq_step)):
        lo, hi = round(f / 10), round((f + freq_step) / 10)
        sub = spec_db[max(lo, 1) - 1:hi, :]                 # R indexing lo:hi drops row 0
        out.append(np.mean(sub > db_threshold))
    return np.asarray(out)


def adi_aeve(x, sr, want_adi=True, want_aeve=True):
    """ADI (Shannon) and AEI (Gini) of the band scores, as soundecology, on one spectrogram."""
    import numpy as np
    wl = int(sr / 10)
    wl += wl % 2
    scores = band_scores(20 * np.log10(spectrogram(x, wl, "hanning")))
    out = {}
    if want_adi:
        p = scores / scores.sum()
        p = p[p > 0]
        out["adi"] = round(float(-np.sum(p * np.log(p))), 6)
    if want_aeve:
        s = np.sort(scores)
        n = len(s)
        out["aeve"] = round(float((2 * np.sum(s * np.arange(1, n + 1)) / s.sum() - (n + 1)) / n), 6)
    return out


def bio(spec512, sr, flim):
    """Bioacoustic Index (soundecology): area of the mean spectrum in dB above its minimum."""
    import numpy as np
    mean_db = 10 * np.log10(np.mean(spec512 ** 2, axis=1))  # mean of 10^(dB/10)
    rows_width = len(mean_db) / (sr / 2)
    seg = mean_db[_r_range(flim[0] * rows_width, flim[1] * rows_width)]
    return float(np.sum((seg - seg.min()) * rows_width))


def _r_range(lo, hi):
    """0-based indices that R's `y[lo:hi]` picks when lo and hi are not whole numbers."""
    import numpy as np
    return np.floor(lo + np.arange(0, math.floor(hi - lo) + 1)).astype(np.int64) - 1


def ndsi(x, sr, anthro, bio_band, fft_w=1024):
    """NDSI as soundecology: Welch spectrum per second, then trapezoid band areas."""
    import numpy as np
    n_sec = len(x) // sr
    if n_sec < 1 or sr < 2 * fft_w or bio_band[1] > sr / 2 or anthro[1] > bio_band[0]:
        return float("nan")
    win = 0.54 - 0.46 * np.cos(2 * np.pi * np.arange(fft_w) / (fft_w - 1))
    step = fft_w - fft_w // 2 + 1                           # oce::pwelch
    starts = np.arange(0, sr - fft_w + 1, step)
    frames = np.lib.stride_tricks.sliding_window_view(x[:n_sec * sr].reshape(n_sec, sr), fft_w, axis=1)
    seg = (frames[:, starts, :] * win).reshape(-1, fft_w)   # one copy; no list of slices
    t = np.arange(1, fft_w + 1) - (fft_w + 1) / 2           # linear detrend, as spec.pgram
    slope = seg @ t / (fft_w * (fft_w ** 2 - 1) / 12)
    seg -= seg.mean(axis=1, keepdims=True)
    seg -= slope[:, None] * t
    z = np.fft.rfft(seg, axis=1)[:, 1:fft_w // 2 + 1]
    power = (z.real ** 2 + z.imag ** 2) / (fft_w * sr)
    spec = power.mean(axis=0) / np.mean(win ** 2)

    def trapz(y):
        return 0.0 if len(y) < 2 else float(y.sum() - (y[0] + y[-1]) / 2)

    rows = len(spec)
    per_hz = rows / (sr / 2)
    n_bio = round((bio_band[1] - bio_band[0]) / (anthro[1] - anthro[0]))
    anthro_bin = trapz(spec[_r_range(round(anthro[0] * per_hz), round(anthro[1] * per_hz))])
    step_rows = per_hz * ((bio_band[1] - bio_band[0]) / n_bio)
    lo = round(bio_band[0] * per_hz)
    hi = lo + step_rows
    bins = []
    for _ in range(n_bio):
        hi = min(hi, rows)
        bins.append(trapz(spec[_r_range(lo, hi)]))
        lo += step_rows
        hi += step_rows
    b = np.asarray([anthro_bin] + bins)
    b = b / np.sqrt(np.sum(b ** 2))
    return float((b[1:].sum() - b[0]) / (b[1:].sum() + b[0]))


def _sh(spec):
    """seewave::sh"""
    import numpy as np
    spec = np.where(spec == 0, 1e-07, spec)
    spec = spec / spec.sum()
    return float(-np.sum(spec * np.log(spec)) / np.log(len(spec)))


def _th(env):
    """seewave::th"""
    import numpy as np
    n = len(env)
    total = env.sum()
    if not np.isfinite(total) or total == 0:
        return 0.0
    env = env / total
    if env.sum() / (n * env[0]) == 1 or env.sum() / n == 1:
        return 0.0
    env = np.where(env == 0, 1e-07, env)
    return float(-np.sum(env * np.log(env)) / np.log(n))


def h_and_m(x, spec512):
    """H = sh(mean spectrum) * th(Hilbert envelope) (seewave::H); M = median envelope (seewave::M)."""
    import numpy as np
    # Hilbert envelope |x + iH(x)| from real FFTs: half the memory of scipy.signal.hilbert
    spec = np.fft.rfft(x)
    spec[0] = 0
    if len(x) % 2 == 0:
        spec[-1] = 0
    env = np.hypot(x, np.fft.irfft(-1j * spec, len(x)))
    mean_spec = spec512.mean(axis=1)
    mean_spec = mean_spec / mean_spec.max()
    mean_spec[mean_spec == 0] = 1e-06
    return _sh(mean_spec) * _th(env), float(np.median(env))


def sub_window_indices(x, sr, opts):
    """Indices of one sub-window; an index that fails is NaN."""
    nan = float("nan")
    want = set(opts["indices"])
    out = {}

    def safe(fun, *args):
        try:
            return fun(*args)
        except Exception:
            return None

    if opts["low_stop_hz"] > 0 and len(x) > 512:
        y = safe(highpass, x, sr, opts["low_stop_hz"])
        x = x if y is None else y
    if "ACI" in want:
        v = safe(aci, x, sr)
        out["aci"] = nan if v is None else v
    if want & {"ADI", "AEve"}:
        v = safe(adi_aeve, x, sr, "ADI" in want, "AEve" in want) or {}
        out.update({k: v.get(k, nan) for k, name in (("adi", "ADI"), ("aeve", "AEve")) if name in want})
    spec512 = safe(spectrogram, x, 512, "hanning") if want & {"Bio", "H", "M"} else None
    if "Bio" in want:
        v = None if spec512 is None else safe(bio, spec512, sr, opts["bio_flim"])
        out["bio"] = nan if v is None else v
    if want & {"H", "M"}:
        v = None if spec512 is None else safe(h_and_m, x, spec512)
        if "H" in want:
            out["h"] = nan if v is None else v[0]
        if "M" in want:
            out["m"] = nan if v is None else v[1]
    if "NDSI" in want:
        v = safe(ndsi, x, sr, opts["anthro"], opts["bio"])
        out["ndsi"] = nan if v is None else v
    return out


# ---------------------------------------------------------------- files

def process_file(task):
    """Return (path, ok, message, rows) for one file."""
    path, opts = task
    try:
        import numpy as np
        import soundfile as sf
        info = sf.info(path)
        sr0, n_in = info.samplerate, info.frames
        if n_in <= 0 or n_in / sr0 > MAX_DURATION_SEC:
            raise ValueError("the file header reports an implausible length (%d samples at %d Hz): "
                             "the file is corrupt" % (n_in, sr0))
        if sr0 > TARGET_RATE:                                # evenly spaced samples, as tuneR::downsample
            sr = TARGET_RATE
            n = int(math.ceil(sr * n_in / sr0))
            step = (n_in - 1) / (n - 1) if n > 1 else 0.0

            ratio = sr0 // sr
            # For a whole-number ratio (48 -> 24 kHz) tuneR's samples are simply every
            # ratio-th sample, apart from the last one; check the largest drift once.
            strided = (sr0 % sr == 0 and n > 2 and
                       math.floor(1 + (n - 2) * step) - 1 == ratio * (n - 2))

            def source_index(k0, k1):
                idx = np.floor(1 + np.arange(k0, k1) * step).astype(np.int64) - 1
                if k1 == n:
                    idx[-1] = n_in - 1                       # R's seq() ends exactly on the last sample
                return idx
        else:
            sr, n = sr0, n_in
            ratio, strided = 1, True

        duration = n / sr
        win = opts["window_sec"]
        split = win > 0 and duration > win
        starts = np.arange(0, duration - 1e-3, win) if split else np.array([0.0])
        if len(starts) > 1 and duration - starts[-1] < MIN_WINDOW_SEC:
            starts = starts[:-1]                             # leftover sliver at the end of the file
        file_id = os.path.splitext(os.path.basename(path))[0]
        names = [col for name, col in INDEX_COLUMNS if name in opts["indices"]]
        rows = []
        with sf.SoundFile(path) as fh:
            def read(k0, k1):                                # output samples k0..k1-1, in one disk read
                # float32 holds 16- and 24-bit samples exactly and halves the memory
                if strided:                                  # a slice: no index arrays
                    last = n_in - 1 if (k1 == n and ratio > 1) else ratio * (k1 - 1)
                    fh.seek(ratio * k0)
                    block = fh.read(last - ratio * k0 + 1, dtype="float32", always_2d=True)[:, 0]
                    out = block[::ratio][:k1 - k0].copy()
                    out[-1] = block[-1]                      # the last sample (differs only at the file end)
                    return out
                idx = source_index(k0, k1)
                fh.seek(int(idx[0]))
                block = fh.read(int(idx[-1] - idx[0] + 1), dtype="float32", always_2d=True)[:, 0]
                return block[idx - idx[0]]

            for i, w_start in enumerate(starts, start=1):
                w_end = min(w_start + (win if win > 0 else duration), duration)
                sub = min(opts["sub_window_sec"], w_end - w_start)
                spans = [(max(1, math.floor(s0 * sr) + 1), min(n, math.ceil(min(s0 + sub, w_end) * sr)))
                         for s0 in np.arange(w_start, w_end - 1e-3, sub)]
                first = min(a for a, _ in spans) - 1
                window = read(first, max(b for _, b in spans))  # whole window: few long reads, not one per minute
                values = {c: [] for c in names}
                for a, b in spans:
                    res = sub_window_indices(window[a - 1 - first:b - first].astype(np.float64), sr, opts)
                    for c in names:
                        values[c].append(res.get(c, float("nan")))
                row = [path, file_id, i, round(float(w_start), 2), round(float(w_end), 2)]
                for c in names:
                    v = np.asarray(values[c], dtype=float)
                    row.append(float(np.nanmean(v)) if np.any(~np.isnan(v)) else float("nan"))
                rows.append(row)
        return path, True, "", rows
    except Exception as e:                                   # one bad file never stops the batch
        return path, False, "%s: %s" % (type(e).__name__, e), []


def write_csv(path, header, rows):
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(header)
        for r in rows:
            w.writerow(["" if isinstance(v, float) and math.isnan(v) else v for v in r])


def pair(text):
    a, b = (float(v) for v in text.split(","))
    return (a, b)


def run_batch(args):
    with open(args.files, encoding="utf-8") as fh:
        files = [line.strip() for line in fh if line.strip()]
    opts = {"indices": [s.strip() for s in args.indices.split(",") if s.strip()],
            "window_sec": args.window_sec, "sub_window_sec": args.sub_window_sec,
            "low_stop_hz": args.low_stop_hz, "anthro": pair(args.anthro),
            "bio": pair(args.bio), "bio_flim": pair(args.bio_flim)}
    unknown = set(opts["indices"]) - {name for name, _ in INDEX_COLUMNS}
    if unknown:
        raise ValueError("unknown indices: %s" % ", ".join(sorted(unknown)))
    tasks = [(f, opts) for f in files]
    t0 = time.time()
    if args.n_workers > 1 and len(files) > 1:
        from multiprocessing import get_context
        with get_context("spawn").Pool(min(args.n_workers, len(files))) as pool:
            results = pool.map(process_file, tasks, chunksize=1)
    else:
        results = [process_file(t) for t in tasks]
    names = [col for name, col in INDEX_COLUMNS if name in opts["indices"]]
    write_csv(args.out, ["input", "file_id", "window_index", "window_start_sec", "window_end_sec"] + names,
              [row for _, _, _, rows in results for row in rows])
    write_csv(args.status, ["input", "ok", "message"], [(p, ok, msg) for p, ok, msg, _ in results])
    print("PAMSOUNDSCAPE files=%d ok=%d seconds=%.1f" %
          (len(files), sum(ok for _, ok, _, _ in results), time.time() - t0))


def main(argv=None):
    args = build_parser().parse_args(argv)
    sys.dont_write_bytecode = True                          # no __pycache__ inside the installed package
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from pam_birdnet_predict import kill_children_with_me   # Windows: workers die with this process
    kill_children_with_me()
    try:
        if args.check:
            from importlib import metadata
            import maad  # noqa: F401  (fails here if the environment is incomplete)
            import numpy  # noqa: F401
            import scipy  # noqa: F401
            import soundfile  # noqa: F401
            versions = {d: metadata.version(d) for d in ("scikit-maad", "numpy", "scipy", "soundfile")}
            print("PAMCHECK " + " ".join("%s=%s" % kv for kv in versions.items()) +
                  " python=%s" % sys.version.split()[0])
            return EXIT_OK
        for needed in ("files", "out", "status"):
            if getattr(args, needed) is None:
                print("error: --%s is required unless --check is given" % needed, file=sys.stderr)
                return EXIT_FATAL
        run_batch(args)
        return EXIT_OK
    except Exception:
        traceback.print_exc()
        return EXIT_FATAL


if __name__ == "__main__":   # required: the workers start with "spawn"
    sys.exit(main())
