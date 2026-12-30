"""Build the portable layout understood by game_update.gd for both platforms."""
import argparse
import pathlib
import zipfile


def package(output, serial, pack, exe, library, debug=False):
    windows = exe.suffix == ".exe"
    platform, suffix = ("windows", "dll") if windows else ("linux", "so")
    engine = "Breach.exe" if windows else "Breach.x86_64"
    target = "debug" if debug else "release"
    native = f"core.{platform}.template_{target}.x86_64.{suffix}"
    if library.name != native or serial <= 0:
        raise ValueError(f"Expected {native} and a positive build serial")
    for source in [pack, exe, library]:
        if not source.is_file() or source.stat().st_size == 0:
            raise ValueError(f"Missing or empty file: {source}")
    if not windows:
        exe.chmod(0o755)
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=5) as archive:
        archive.write(exe, "Breach/" + engine)
        archive.write(pack, "Breach/Breach.pck")
        archive.write(library, "Breach/" + native)
        archive.writestr("Breach/version.txt", f"breach-{serial}\n")
    with zipfile.ZipFile(output) as archive:
        if archive.testzip():
            raise ValueError("Corrupt ZIP")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--debug", action="store_true", help="Package a debug export with its debug extension")
    parser.add_argument("output", type=pathlib.Path)
    parser.add_argument("serial", type=int)
    for arg in ["pack", "exe", "library"]:
        parser.add_argument(arg, type=pathlib.Path)
    package(**vars(parser.parse_args()))
