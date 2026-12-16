#!/usr/bin/env python3
"""Species expected at a place and time of year, from BirdNET's location model.

Uses the `birdnet` Python package (tested against 1.7.x; pamline needs >= 1.7): its geo
("meta") model gives, for a latitude, longitude and week of the year, the chance
that each species of the BirdNET v2.4 species list occurs there, the same model
the BirdNET Analyzer uses for its species list. pamline starts this script in
its Python inference environment, like `pam_birdnet_predict.py`.

Inputs
    --points-file  CSV with the columns latitude and longitude, one row per place
    --weeks        comma-separated weeks, 1 to 48 (4 per month); left out = the
                   whole year (the model's year-round mode)
    --threshold    smallest chance for a species to be listed (default 0.03,
                   the Analyzer's default)
    --lang         label language (default en_us)
    --app-data     folder where the package keeps its models; the location model
                   (about 46 MB) is downloaded there on first use
    --download     only make sure the location model is present, then exit
Outputs
    --out          CSV: species ("Genus species_Common name"), probability (the
                   highest chance over all places and weeks), n_points (in how
                   many places it reached the threshold)
Exit status
    0  done
    2  nothing could be done (model could not be loaded, bad arguments, ...)
"""
import argparse
import csv
import os
import sys
import time

EXIT_OK = 0
EXIT_FATAL = 2


def build_parser():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--points-file", help="CSV with latitude and longitude columns")
    p.add_argument("--weeks", default="", help="comma-separated weeks 1-48; empty = whole year")
    p.add_argument("--threshold", type=float, default=0.03)
    p.add_argument("--lang", default="en_us")
    p.add_argument("--version", default="2.4")
    p.add_argument("--app-data", help="folder where the birdnet package keeps its models")
    p.add_argument("--download", action="store_true",
                   help="only fetch the location model and exit")
    p.add_argument("--out", help="CSV to write")
    return p


def read_points(path):
    """Rows of latitude and longitude as floats; an unusable row is an error."""
    points = []
    with open(path, newline="", encoding="utf-8") as fh:
        reader = csv.DictReader(fh)
        if not reader.fieldnames or not {"latitude", "longitude"} <= set(reader.fieldnames):
            raise ValueError("the points file needs the columns latitude and longitude")
        for i, row in enumerate(reader, start=2):
            try:
                lat, lon = float(row["latitude"]), float(row["longitude"])
            except (TypeError, ValueError):
                raise ValueError(f"line {i} of the points file is not a number")
            if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
                raise ValueError(f"line {i}: latitude {lat} and longitude {lon} are out of range")
            points.append((lat, lon))
    if not points:
        raise ValueError("the points file has no rows")
    return points


def parse_weeks(text):
    """None for the whole year, else a list of ints between 1 and 48."""
    text = (text or "").strip()
    if not text:
        return None
    weeks = []
    for part in text.split(","):
        part = part.strip()
        if not part:
            continue
        week = int(part)
        if not 1 <= week <= 48:
            raise ValueError(f"week {week} is not between 1 and 48")
        weeks.append(week)
    return sorted(set(weeks)) or None


def combine(runs, threshold):
    """Highest chance per species over places and weeks, and the number of places.

    `runs` is a list of (place_index, species_probs) pairs; returns the species
    indices that reach `threshold`, with their highest chance and place count.
    """
    import numpy as np
    n_places = max(i for i, _ in runs) + 1
    best = np.zeros_like(runs[0][1], dtype=np.float64)
    per_place = [np.zeros_like(best) for _ in range(n_places)]
    for place, probs in runs:
        probs = np.asarray(probs, dtype=np.float64)
        best = np.maximum(best, probs)
        per_place[place] = np.maximum(per_place[place], probs)
    n_points = sum((p >= threshold).astype(int) for p in per_place)
    keep = np.nonzero(best >= threshold)[0]
    return keep, best[keep], n_points[keep]


def main(argv=None):
    args = build_parser().parse_args(argv)
    if args.app_data:
        # must be set before `birdnet` is imported: the package reads it at import
        os.environ["BIRDNET_APP_DATA"] = args.app_data
    if not args.download and not (args.points_file and args.out):
        print("error: --points-file and --out are required unless --download is given",
              file=sys.stderr)
        return EXIT_FATAL
    t0 = time.time()
    try:
        weeks = parse_weeks(args.weeks)
        points = read_points(args.points_file) if args.points_file else []
        import birdnet
        model = birdnet.load("geo", args.version, "tf", lang=args.lang)
        if args.download:
            from birdnet.utils.local_data import get_model_path
            print(f"PAMDOWNLOAD model={get_model_path('geo', args.version, 'tf', 'fp32')}")
            return EXIT_OK
        runs = []
        # min_confidence 0: keep every chance, the threshold is applied here
        with model.predict_session(min_confidence=0.0) as session:
            for place, (lat, lon) in enumerate(points):
                for week in (weeks if weeks else [None]):
                    result = session.run(lat, lon, week=week)
                    runs.append((place, result.species_probs))
                    labels = result.species_list
        keep, best, n_points = combine(runs, args.threshold)
    except Exception as e:                                   # noqa: BLE001
        print(f"error: {type(e).__name__}: {e}", file=sys.stderr)
        return EXIT_FATAL
    order = best.argsort()[::-1]
    with open(args.out, "w", newline="", encoding="utf-8") as fh:
        writer = csv.writer(fh)
        writer.writerow(["species", "probability", "n_points"])
        for i in order:
            writer.writerow([str(labels[keep[i]]), f"{best[i]:.6f}", int(n_points[i])])
    print(f"PAMSPECIES points={len(points)} weeks={len(weeks) if weeks else 'year'} "
          f"species={len(keep)} seconds={time.time() - t0:.1f}")
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
