#!/usr/bin/env python3
"""Set the React Native package and sample versions for a stable patch release."""

import json
import re
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


def stable_version(value):
    if not re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", value):
        raise ValueError(f"expected a stable version like 1.2.3, got {value!r}")
    return tuple(int(part) for part in value.split("."))


def bump(new):
    version_file = Path("VERSION")
    current = version_file.read_text(encoding="utf-8").strip()
    old_parts, new_parts = stable_version(current), stable_version(new)
    if new_parts[:2] != old_parts[:2] or new_parts < old_parts:
        raise ValueError(f"{new} must be a patch release of {current}")

    manifests = {}
    for filename in (
        "Rokt.Widget/package.json",
        "Rokt.Widget/package-lock.json",
        "RoktSampleApp/package.json",
        "ExpoTestApp/package.json",
    ):
        path = Path(filename)
        manifest = json.loads(path.read_text(encoding="utf-8"))
        if manifest["version"] not in (current, new):
            raise ValueError(f"{path} has an unexpected package version")
        manifest["version"] = new
        if path.name == "package-lock.json":
            root = manifest["packages"][""]
            if root["version"] not in (current, new):
                raise ValueError(f"{path} has an unexpected root package version")
            root["version"] = new
        if path.parent.name in ("RoktSampleApp", "ExpoTestApp"):
            dependencies = manifest["dependencies"]
            package = "@rokt/react-native-sdk"
            tarball = "file:../Rokt.Widget/rokt-react-native-sdk-{}.tgz"
            if dependencies[package] not in (tarball.format(current), tarball.format(new)):
                raise ValueError(f"{path} has an unexpected {package} tarball")
            dependencies[package] = tarball.format(new)
        manifests[path] = json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"

    # Replace complete files on the same filesystem. VERSION goes last so the same bump can be retried.
    with TemporaryDirectory(prefix=".bump-version-", dir=".") as temporary:
        staged = Path(temporary)
        for index, (path, contents) in enumerate(manifests.items()):
            (staged / str(index)).write_text(contents, encoding="utf-8")
        (staged / "VERSION").write_text(new + "\n", encoding="utf-8")
        for index, path in enumerate(manifests):
            (staged / str(index)).replace(path)
        (staged / "VERSION").replace(version_file)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] != "patch":
        sys.exit(f"usage: {sys.argv[0]} <version> patch (only patch releases are supported)")
    try:
        bump(sys.argv[1])
    except (KeyError, OSError, ValueError) as error:
        sys.exit(f"{sys.argv[0]}: {error}")
