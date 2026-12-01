"""Reject known DEBUG-only TiebaArc scenario markers in the unpacked app."""

import argparse
import mmap
import re
from pathlib import Path


# Raw bytes cover Swift metadata and the string table even in stripped Mach-O
# files, as well as text resources and asset names retained inside Assets.car.
MARKERS = re.compile(
    rb"-p(?:34Scenario|39SignScenario|41Scenario|41Onboarding|49Clipboard|49AutoSign|50Settings|59ForcePromotion)|"
    rb"P(?:34Populated|34|35|41)Scenario|DebugOfflineScenario|"
    rb"demo\.tieba\.invalid|offline-p41\.tieba\.invalid|TIEBA_DEBUG_INSTALLED_(?:VERSION|BUILD)|"
    rb"TiebaArc-P41-OFFLINE-ONLY|p39-fixture-|p41-offline-|P38Video",
    re.IGNORECASE,
)


def check(app):
    if not app.is_dir() or not (app / "Info.plist").is_file():
        raise ValueError(f"Missing app bundle or Info.plist: {app}")
    for path in app.rglob("*"):
        relative = str(path.relative_to(app))
        found = MARKERS.search(relative.encode("utf-8"))
        if not found and path.is_file() and path.stat().st_size:
            with path.open("rb") as stream, mmap.mmap(
                stream.fileno(), 0, access=mmap.ACCESS_READ
            ) as data:
                found = MARKERS.search(data)
                if found:
                    raise ValueError(f"DEBUG scenario marker {found[0]!r} in {relative}")
        if found:
            raise ValueError(f"DEBUG scenario resource: {relative}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    try:
        check(parser.parse_args().app)
    except (ValueError, OSError) as error:
        parser.exit(1, f"{error}\n")
