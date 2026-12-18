"""Stage only verified private input for the ahead-of-time compiler."""
import hashlib
import json
from pathlib import Path
import shutil
import sys

EXPECTED = "90b412680943fe89a3098ca72bbce3ec0ad442c2f77bd51726ab985c8021eaf5"


def verify(path):
    if not path.is_file() or path.is_symlink() or not 4 <= path.stat().st_size <= 128 * 1024**2:
        raise ValueError("Expected default.xex from your own ISO")
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for piece in iter(lambda: stream.read(1024**2), b""):
            digest.update(piece)
    if digest.hexdigest() != EXPECTED:
        raise ValueError("Incompatible default.xex. Expected Media ID 23955AA4")


def stage(source, bridge, work):
    verify(source)
    spec = json.loads((bridge / "disc-manifest.json").read_text())
    disc = spec["discs"]["1"]
    if (spec["title_id"], disc["media_id"], disc["executables"]["default.xex"]) != (
        "4541098E", "23955AA4", EXPECTED
    ):
        raise ValueError("The pinned integration manifest has changed")
    dest = work / "input" / "default.xex"
    dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    shutil.copyfile(source, dest)
    verify(dest)
    for filename in ["crysis3_manifest.toml", "templates/codegen/register_cpp.inja"]:
        (work / filename).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(bridge / filename, work / filename)


if __name__ == "__main__":
    try:
        source = Path(sys.argv[1])
        if len(sys.argv) == 2:
            verify(source)
        else:
            stage(source, Path(sys.argv[2]), Path(sys.argv[3]))
    except (OSError, ValueError, KeyError) as error:
        sys.exit(str(error))
