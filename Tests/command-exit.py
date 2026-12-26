"""Check the real AppKit process, including asynchronous and partial failures."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


contents = Path(sys.argv[1]).resolve() / "Contents"
app = contents / "MacOS/MacRARPlus"
rar = contents / "Resources/rar"
payload = b"MacRAR Plus command test\n"


def expect(code, flag, *files, password=None):
    env = dict(os.environ, MACRAR_DEBUG_NONINTERACTIVE="1")
    env.pop("MACRAR_DEBUG_PASSWORD", None)
    if password is not None:
        env["MACRAR_DEBUG_PASSWORD"] = password
    run = subprocess.run([app, flag, *files], env=env, capture_output=True, timeout=45)
    if run.returncode != code:
        raise AssertionError((flag, files, code, run.returncode, run.stdout, run.stderr))
    print("PASS", flag, [p.name for p in files], "exit", code)


with tempfile.TemporaryDirectory(prefix="MacRAR-commands-") as tmp:
    root = Path(tmp).resolve()
    sample = root / "sample.txt"
    sample.write_bytes(payload)
    good = root / "good.rar"
    broken = root / "broken.rar"
    locked = root / "locked.rar"
    for archive, options in [(good, []), (locked, ["-hpExample"])]:
        subprocess.run([rar, "a", "-cfg-", "-idq", "-ma5", "-m0", *options,
                        "--", archive, sample.name], cwd=root, check=True)
    data = bytearray(good.read_bytes())
    data[data.index(payload)] ^= 1  # Keep the listing valid, break the file CRC.
    broken.write_bytes(data)
    missing = root / "missing.rar"
    expect(1, "--extract-folder", broken)
    assert not (root / "broken/sample.txt").exists()
    expect(1, "--extract-folder", missing)
    expect(1, "--extract-folder")
    expect(1, "--extract-folder", locked, password="__cancel__")
    expect(1, "--extract-folder", locked, password="wrong")
    expect(0, "--extract-folder", locked, password="Example")
    assert (root / "locked/sample.txt").read_bytes() == payload
    expect(1, "--extract-folder", broken, good)
    assert (root / "good/sample.txt").read_bytes() == payload
    second = root / "second.rar"
    second.write_bytes(good.read_bytes())
    expect(0, "--extract-folder", second)
    assert (root / "second/sample.txt").read_bytes() == payload
    expect(0, "--test", good)
    expect(1, "--test", good, broken)
    expect(1, "--test", missing, good)
    expect(1, "--compress-zip", sample, missing)
    assert not sample.with_suffix(".zip").exists()
    expect(0, "--compress-zip", sample)
    assert sample.with_suffix(".zip").is_file()
    sample.unlink()
    expect(1, "--extract-here", broken)
    assert not sample.exists()
    expect(0, "--extract-here", good)
    assert sample.read_bytes() == payload
    assert not list(root.rglob(".macrarplus-stage-*"))
