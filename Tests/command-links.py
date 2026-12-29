"""Exercise ZIP link handling through the packaged application's Finder commands."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile


app = Path(sys.argv[1]).resolve() / "Contents/MacOS/MacRARPlus"
env = dict(os.environ, MACRAR_DEBUG_NONINTERACTIVE="1")
env.pop("MACRAR_DEBUG_PASSWORD", None)


def expect(code, flag, archive):
    before = archive.read_bytes()
    run = subprocess.run([app, flag, archive], env=env, capture_output=True, timeout=45)
    if run.returncode != code:
        raise AssertionError((flag, archive.name, code, run.returncode, run.stdout, run.stderr))
    assert archive.read_bytes() == before, archive.name
    assert not list(archive.parent.rglob(".macrarplus-stage-*")), archive.name
    print("PASS", flag, archive.name, "exit", code)


def link(z, name, target, method=zipfile.ZIP_STORED):
    entry = zipfile.ZipInfo(name)
    entry.create_system = 3
    entry.external_attr = 0o120755 << 16
    z.writestr(entry, target, compress_type=method)


def check_tree(folder, expected):
    assert folder.is_dir() and not folder.is_symlink(), folder
    for name, target, member, payload in expected:
        path, file = folder / name, folder / member
        assert path.is_symlink() and os.readlink(path) == target, path
        assert not file.is_symlink() and file.read_bytes() == payload, file
        assert path.resolve(strict=True) == file.resolve(strict=True), path
    assert (folder / "__MACOSX/._Project").read_bytes() == b"metadata"
    assert sum(p.is_file() for p in folder.rglob("*")) == 2 * len(expected) + 1


with tempfile.TemporaryDirectory(prefix="MacRAR-links-") as tmp:
    root = Path(tmp).resolve()
    good = root / "Arşiv örneği.zip"
    output = good.with_suffix("")
    project = "Site Kodları/node_modules"
    expected = []
    with zipfile.ZipFile(good, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("__MACOSX/._Project", b"metadata")
        # Cross a batch boundary in non-alphabetical order. Include literal
        # wildcard names, same-length targets and links preceding their files.
        for i in list(range(35, -1, -2)) + list(range(0, 36, 2)):
            tool = {0: "aracı[1]?", 1: "aracı[1]x"}.get(i, f"tool {i}")
            name = f"{project}/.bin/{tool}"
            member = f"paket {i}/yazılım.js"
            target = f"../{member}"
            payload = f"file {i}\n".encode()
            if i % 2:
                z.writestr(f"{project}/{member}", payload)
            link(z, name, target, zipfile.ZIP_STORED if i % 2 else zipfile.ZIP_DEFLATED)
            if not i % 2:
                z.writestr(f"{project}/{member}", payload)
            expected.append((name, target, f"{project}/{member}", payload))
    expect(0, "--test", good)
    assert not os.path.lexists(output)
    expect(0, "--extract-folder", good)
    check_tree(output, expected)

    # Both actions must keep the tree together and protect earlier extractions.
    existing = output / expected[0][2]
    existing.write_bytes(b"local edit")
    expect(0, "--extract-folder", good)
    check_tree(root / (good.stem + " 2"), expected)
    expect(0, "--extract-here", good)
    check_tree(root / (good.stem + " 3"), expected)
    fresh = root / "Fresh.zip"
    fresh.write_bytes(good.read_bytes())
    expect(0, "--extract-here", fresh)
    check_tree(fresh.with_suffix(""), expected)
    assert not os.path.lexists(root / "Site Kodları")
    assert existing.read_bytes() == b"local edit"
    assert all(os.readlink(output / name) == target for name, target, _, _ in expected)

    sentinel = root / "outside"
    sentinel.write_bytes(b"preserve")
    for case, target in [
        ("missing", "../missing"), ("escape", "../../outside"),
        ("absolute", str(sentinel)), ("chain", "first"), ("loop", "second"),
        ("folder", "../files"), ("empty", b""), ("invalid-utf8", b"\xff"),
    ]:
        bad = root / (case + ".zip")
        with zipfile.ZipFile(bad, "w") as z:
            z.writestr("files/data", b"new")
            link(z, "bin/first", "../files/data")
            link(z, "bin/second", target)
        expect(1, "--extract-folder", bad)
        assert not os.path.lexists(bad.with_suffix("")), case
        assert sentinel.read_bytes() == b"preserve"

    corrupt = root / "corrupt.zip"
    with zipfile.ZipFile(corrupt, "w") as z:
        z.writestr("files/data", b"new")
        link(z, "bin/link", "../files/data")
    data = bytearray(corrupt.read_bytes())
    data[data.index(b"../files/data") + 3] ^= 1
    corrupt.write_bytes(data)
    expect(1, "--test", corrupt)
    expect(1, "--extract-folder", corrupt)
    assert not os.path.lexists(corrupt.with_suffix(""))
