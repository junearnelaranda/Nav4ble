"""Exports the photos people sent to NavAble, ready to add to the Roboflow
dataset so the AI learns features as they look in the Philippines.

What it does:
- Collects report photos (with the AI's guess and the admin's review status),
  feature-guide photos (with the feature the contributor chose) and the
  place photos admins added (unlabelled).
- Skips rejected reports and guides, and anyone listed in --exclude-users
  (people who asked to keep their photos out of training).
- Skips photos sent more than once, so a repeat cannot land in both the
  training and the test set.
- Saves each photo with GPS and other EXIF data removed, into a folder per
  feature, and writes manifest.csv. No names or email addresses are saved.
- With --upload, sends the photos to the Roboflow project as unlabelled
  images, tagged "philippines", for labelling there.

Getting the rows, either:
  set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY (Supabase > Project
  Settings > API; keep the key secret and never commit it), or
  pass --rows rows.json (from the SQL in ROWS_SQL, run in Supabase's SQL
  editor and saved as JSON).

Usage:
  python ai/export_navable_photos.py --out ai/exports/2026-12-08
  python ai/export_navable_photos.py --out ... --upload   (needs ROBOFLOW_API_KEY)
"""
import argparse
import csv
import io
import json
import os
import sys
import urllib.request

LABELS = ["accessible_entrance", "accessible_restroom", "elevator", "ramp", "tactile"]
GOOD_REPORT = {"Verified", "Resolved"}
OPEN_REPORT = {"Pending", "In Review"}
GOOD_GUIDE = {"Approved"}
OPEN_GUIDE = {"Pending"}

ROWS_SQL = """
select 'report' as source, i.image_id::text as id, i.image_url as url,
       r.status, i.user_id::text as user_id,
       (select a.detected_feature from ai_results a where a.image_id = i.image_id
        order by a.confidence_score desc nulls last limit 1) as label,
       (select max(a.confidence_score) from ai_results a where a.image_id = i.image_id) as confidence
from images i left join reports r on r.image_id = i.image_id
union all
select 'guide', g.guide_id::text, g.feature_photo_url, g.status, g.user_id::text,
       f.ai_label, null
from feature_guides g join accessibility_features f on f.feature_id = g.feature_id;
"""


def choose(rows, include_pending=False, excluded_users=()):
    """The rows to export, each with a folder name. Rejected and unknown
    statuses are left out; pending ones only when asked for."""
    excluded = set(excluded_users)
    chosen = []
    seen_urls = set()
    for row in rows:
        url = (row.get("url") or "").strip()
        if not url.startswith("https://") or url in seen_urls:
            continue
        if row.get("user_id") in excluded:
            continue
        status = row.get("status") or ""
        source = row.get("source")
        if source == "report" and not status:
            # A photo an admin added to a place's gallery, not a report.
            row = {**row, "source": "place"}
            source = "place"
        if source == "place":
            seen_urls.add(url)
            chosen.append({**row, "url": url, "folder": "unlabelled", "reviewed": True})
            continue
        good, open_ = (GOOD_GUIDE, OPEN_GUIDE) if source == "guide" else (GOOD_REPORT, OPEN_REPORT)
        if status not in good and not (include_pending and status in open_):
            continue
        label = row.get("label") if row.get("label") in LABELS else None
        seen_urls.add(url)
        chosen.append({**row, "url": url, "folder": label or "unlabelled",
                       "reviewed": status in good})
    # When the same photo was sent twice, the first copy is kept: put the
    # most trusted labels first (reviewed before pending, a contributor's
    # chosen feature before the AI's guess, labelled before unlabelled).
    chosen.sort(key=lambda r: (not r["reviewed"], r["source"] != "guide",
                               r["folder"] == "unlabelled"))
    return chosen


def file_name(row):
    return f"{row['source']}_{row['id']}.jpg"


def strip_metadata(data):
    """The photo as a JPEG without EXIF (GPS, camera, time), upright."""
    from PIL import Image, ImageOps
    image = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    out = io.BytesIO()
    image.save(out, "JPEG", quality=92)
    return out.getvalue()


def image_hash(data):
    """A 64-bit average hash: near-identical photos (re-sent or re-saved)
    differ in only a few bits."""
    from PIL import Image
    small = Image.open(io.BytesIO(data)).convert("L").resize((8, 8), Image.BILINEAR)
    pixels = list(small.getdata())
    mean = sum(pixels) / len(pixels)
    return sum(1 << i for i, p in enumerate(pixels) if p > mean)


def is_repeat(hash_, seen, max_bits=5):
    return any(bin(hash_ ^ other).count("1") <= max_bits for other in seen)


def fetch(url, headers=None):
    request = urllib.request.Request(url, headers=headers or {})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def rows_from_supabase():
    base = os.environ["SUPABASE_URL"].rstrip("/") + "/rest/v1/"
    key = os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    headers = {"apikey": key, "Authorization": f"Bearer {key}"}

    def table(name, columns):
        return json.loads(fetch(f"{base}{name}?select={columns}", headers))

    images = table("images", "image_id,image_url,user_id")
    reports = {r["image_id"]: r for r in table("reports", "image_id,status") if r["image_id"]}
    results = {}
    for a in table("ai_results", "image_id,detected_feature,confidence_score"):
        best = results.get(a["image_id"])
        if best is None or (a["confidence_score"] or 0) > (best["confidence_score"] or 0):
            results[a["image_id"]] = a
    features = {f["feature_id"]: f["ai_label"] for f in table("accessibility_features", "feature_id,ai_label")}
    rows = []
    for i in images:
        ai = results.get(i["image_id"]) or {}
        rows.append({"source": "report", "id": i["image_id"], "url": i["image_url"],
                     "status": (reports.get(i["image_id"]) or {}).get("status"),
                     "user_id": i["user_id"], "label": ai.get("detected_feature"),
                     "confidence": ai.get("confidence_score")})
    for g in table("feature_guides", "guide_id,feature_photo_url,status,user_id,feature_id"):
        rows.append({"source": "guide", "id": g["guide_id"], "url": g["feature_photo_url"],
                     "status": g["status"], "user_id": g["user_id"],
                     "label": features.get(g["feature_id"]), "confidence": None})
    return rows


def upload(out_dir, chosen):
    from roboflow import Roboflow
    project = Roboflow(api_key=os.environ["ROBOFLOW_API_KEY"]).workspace("nav-able") \
        .project("navable-accessibility-detection")
    batch = "navable-philippines-" + os.path.basename(os.path.normpath(out_dir))
    for row in chosen:
        tags = ["philippines", f"navable-{row['source']}", f"hint-{row['folder']}"]
        if not row["reviewed"]:
            tags.append("not-reviewed")
        project.upload(os.path.join(out_dir, row["folder"], file_name(row)),
                       batch_name=batch, tag_names=tags)
    print(f"Uploaded {len(chosen)} photos to Roboflow, batch {batch}. Label them in Annotate.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", required=True, help="folder to save photos in")
    parser.add_argument("--rows", help="rows.json instead of reading Supabase")
    parser.add_argument("--include-pending", action="store_true",
                        help="also export photos not reviewed yet")
    parser.add_argument("--exclude-users", help="text file, one user ID per line")
    parser.add_argument("--upload", action="store_true", help="upload to Roboflow")
    args = parser.parse_args(argv)

    rows = json.load(open(args.rows, encoding="utf-8")) if args.rows else rows_from_supabase()
    excluded = []
    if args.exclude_users:
        excluded = [line.strip() for line in open(args.exclude_users, encoding="utf-8") if line.strip()]
    chosen = choose(rows, args.include_pending, excluded)

    saved, hashes, repeats = [], [], 0
    for row in chosen:
        folder = os.path.join(args.out, row["folder"])
        os.makedirs(folder, exist_ok=True)
        try:
            data = strip_metadata(fetch(row["url"]))
        except Exception as error:  # a missing or broken photo: skip it
            print(f"skipped {row['source']} {row['id']}: {error}", file=sys.stderr)
            continue
        hash_ = image_hash(data)
        if is_repeat(hash_, hashes):
            repeats += 1  # the same photo sent again: keep the first
            continue
        hashes.append(hash_)
        with open(os.path.join(folder, file_name(row)), "wb") as f:
            f.write(data)
        saved.append(row)

    with open(os.path.join(args.out, "manifest.csv"), "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["file", "feature_hint", "source", "status", "reviewed", "ai_confidence"])
        for row in saved:
            writer.writerow([f"{row['folder']}/{file_name(row)}", row["folder"], row["source"],
                             row.get("status"), row["reviewed"], row.get("confidence") or ""])
    counts = {}
    for row in saved:
        counts[row["folder"]] = counts.get(row["folder"], 0) + 1
    print(f"Skipped {repeats} repeated photos.")
    print(f"Saved {len(saved)} photos to {args.out}: " +
          ", ".join(f"{k} {v}" for k, v in sorted(counts.items())))
    if args.upload:
        upload(args.out, saved)


if __name__ == "__main__":
    main()
