r"""
Overnight SLEAP pipeline for the 3-tadpole night (group 3-A, 3-4 August 2019).

For every .avi in VIDEO_DIR, one after another:
  1. brighten it with ffmpeg (the student's settings)   -> Brightened\<name>.avi
  2. run SLEAP inference with both models + tracking     -> SLP\<name>.predictions.slp
  3. export an analysis .h5 for MATLAB                   -> H5\<name>.h5

Each step is skipped if its output already exists, so the script can be stopped
and started again. Everything is logged to pipeline_log.txt in VIDEO_DIR.

Run it from the (sleap_env) command window:
    python run_sleap_overnight.py --test     (first video only - do this first)
    python run_sleap_overnight.py            (all videos)
Options:
    --thr 0.1     detection threshold (peak_threshold); results go to SLP_thr0.1 and H5_thr0.1
    --only 006    only videos whose name contains this text
"""
import subprocess, sys, time, datetime, re
from pathlib import Path

# ======================= EDIT THESE THREE PATHS ==============================
VIDEO_DIR = Path(r"G:\Tadpoles\3Tadpoles_perturbation\3Tadpoles_20190803_11-35\Dark")
CENTROID  = Path(r"C:\SLEAP\models\261105_220909.centroid.n=415")
INSTANCE  = Path(r"C:\SLEAP\models\261105_222023.centered_instance.n=415")
# =============================================================================

N_ANIMALS = 3
BRIGHTEN = "eq=gamma=1.8:contrast=1.5:brightness=0.21"   # as in the student's .bat

OUT_BRIGHT = VIDEO_DIR / "Brightened"
def _arg(name):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else None
THR  = _arg("--thr")                                  # None = SLEAP's default threshold
ONLY = _arg("--only")
_suffix = f"_thr{THR}" if THR else ""
OUT_SLP    = VIDEO_DIR / ("SLP" + _suffix)
OUT_H5     = VIDEO_DIR / ("H5" + _suffix)
LOG        = VIDEO_DIR / "pipeline_log.txt"


def log(msg):
    line = f"{datetime.datetime.now():%Y-%m-%d %H:%M:%S}  {msg}"
    print(line, flush=True)
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(line + "\n")


def run(cmd):
    """Run a command, log its output tail, return True if it succeeded."""
    log("RUN  " + " ".join(f'"{c}"' if " " in str(c) else str(c) for c in cmd))
    # show the program's own output live (progress bars included), keep the last lines for the log
    p = subprocess.Popen([str(c) for c in cmd], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                         text=True, errors="replace", bufsize=1)
    tail = []
    for line in p.stdout:
        sys.stdout.write(line); sys.stdout.flush()
        if line.strip():
            tail = (tail + [line.rstrip()])[-15:]
    p.wait()
    for t in tail:
        log("     " + t)
    if p.returncode != 0:
        log(f"FAILED (exit code {p.returncode})")
    return p.returncode == 0


def flag(help_text, *names):
    """Pick whichever spelling of a command-line flag this SLEAP version uses."""
    for n in names:
        if re.search(re.escape(n) + r"\b", help_text):
            return n
    return None


def check_setup():
    ok = True
    for p, what in [(VIDEO_DIR, "video folder"), (CENTROID, "centroid model"), (INSTANCE, "centered-instance model")]:
        if not p.exists():
            log(f"NOT FOUND: {what}: {p}"); ok = False
    for exe in (["ffmpeg", "-version"], ["sleap-nn", "track", "--help"]):
        try:
            subprocess.run(exe, capture_output=True, text=True, check=True)
        except Exception as e:
            log(f"Cannot run {exe[0]}: {e}"); ok = False
    try:
        import torch
        log(f"GPU: {torch.cuda.get_device_name(0)}" if torch.cuda.is_available() else "WARNING: no GPU - inference will be very slow")
    except Exception:
        log("WARNING: could not check the GPU")
    return ok


def build_track_cmd(video, out_slp):
    h = subprocess.run(["sleap-nn", "track", "--help"], capture_output=True, text=True)
    h = h.stdout + h.stderr
    f_data   = flag(h, "--data_path", "--data-path", "-i")
    f_model  = flag(h, "--model_paths", "--model-paths", "-m")
    f_out    = flag(h, "--output_path", "--output-path", "-o")
    f_track  = flag(h, "--tracking", "-t")
    f_device = flag(h, "--device")
    f_cand   = flag(h, "--candidates_method", "--candidates-method")
    f_maxtr  = flag(h, "--max_tracks", "--max-tracks")
    f_maxin  = flag(h, "--max_instances", "--max-instances")
    if not (f_data and f_model and f_out):
        raise RuntimeError("Could not recognise the sleap-nn track options; send the output of 'sleap-nn track --help'.")
    cmd = ["sleap-nn", "track", f_data, video, f_model, CENTROID, f_model, INSTANCE, f_out, out_slp]
    if f_device: cmd += [f_device, "cuda"]
    if f_maxin:  cmd += [f_maxin, N_ANIMALS]
    if THR:
        f_thr = flag(h, "--peak_threshold", "--peak-threshold")
        if f_thr: cmd += [f_thr, THR]
        else: log("WARNING: no peak_threshold option found - default threshold used")
    if f_track:
        cmd += [f_track]
        if f_cand and f_maxtr:                       # cap the number of tracks at the number of animals
            cmd += [f_cand, "local_queues", f_maxtr, N_ANIMALS]
    else:
        log("WARNING: no tracking option found - identities will not be linked")
    return cmd


def export_h5(slp, h5):
    # 1) the sleap-convert command, if this version has it
    try:
        if run(["sleap-convert", "--format", "analysis", "-o", h5, slp]) and h5.exists():
            return True
    except FileNotFoundError:
        log("sleap-convert not available, trying sleap-io")
    # 2) sleap-io (the file library behind SLEAP 1.5+)
    try:
        import sleap_io as sio
        labels = sio.load_slp(str(slp))
        for fmt in ("analysis_h5", "analysis"):
            try:
                sio.save_file(labels, str(h5), format=fmt)
                if h5.exists():
                    log(f"     exported with sleap-io (format '{fmt}')")
                    return True
            except Exception as e:
                log(f"     sleap-io format '{fmt}': {e}")
    except Exception as e:
        log(f"     sleap-io export failed: {e}")
    log("Could not export the .h5 automatically - export it in the SLEAP GUI "
        "(File > Export Analysis HDF5) from the .slp file.")
    return False


def main():
    test = "--test" in sys.argv
    for d in (OUT_BRIGHT, OUT_SLP, OUT_H5):
        d.mkdir(exist_ok=True)
    log("=" * 70)
    log("Start" + (" (TEST: first video only)" if test else ""))
    if not check_setup():
        log("Setup problem - nothing was run."); return

    videos = sorted(VIDEO_DIR.glob("*.avi"))
    if ONLY: videos = [v for v in videos if ONLY in v.name]
    if test: videos = videos[:1]
    if THR: log(f"Detection threshold {THR}; output to {OUT_SLP.name} and {OUT_H5.name}")
    log(f"{len(videos)} video(s) to process")

    for i, v in enumerate(videos, 1):
        t0 = time.time()
        bright = OUT_BRIGHT / v.name
        slp = OUT_SLP / (v.stem + ".predictions.slp")
        h5 = OUT_H5 / (v.stem + ".h5")                # same base name as the original video
        log(f"--- [{i}/{len(videos)}] {v.name}")

        if not bright.exists():
            tmp = bright.with_suffix(".tmp.avi")
            if not run(["ffmpeg", "-y", "-i", v, "-vf", BRIGHTEN, "-c:v", "libx264", "-crf", "15",
                        "-pix_fmt", "yuv420p", "-fps_mode", "passthrough", "-an", tmp]):
                continue
            tmp.rename(bright)                        # only complete files get the final name
        else:
            log("     brightened file exists - skipped")

        if not slp.exists():
            tmp = slp.with_name(slp.stem + ".tmp.slp")
            if not run(build_track_cmd(bright, tmp)) or not tmp.exists():
                continue
            tmp.rename(slp)
        else:
            log("     predictions exist - skipped")

        if not h5.exists():
            export_h5(slp, h5)
        else:
            log("     .h5 exists - skipped")
        log(f"     done in {(time.time() - t0) / 60:.1f} min")

    log("Finished.")


if __name__ == "__main__":
    main()
