"""After a model's points moved a little: gives the new unwrap cache the old lightmap layout, so that light baked before still fits.
  python tools/keep_lightmap.py <model.obj>...      compares with the cache in the last commit
Order: change the .obj, import, run this, delete the imported .mesh (or touch the .obj) and import again.
Godot's cache is 32 bit numbers: how many entries, then for each its hash (4), the map's size (2), how many vertices, which corner each
came from, their places on the map (2 each), how many indices, the indices.
"""
import struct
import subprocess
import sys


def read(data):
    ints = struct.unpack("<%di" % (len(data) // 4), data[:len(data) // 4 * 4])
    at, entries = 1, []
    for _ in range(ints[0]):
        mark, size, count = ints[at:at + 4], ints[at + 4:at + 6], ints[at + 6]
        at += 7
        source = ints[at:at + count]
        at += count
        spots = [tuple(ints[at + 2 * i:at + 2 * i + 2]) for i in range(count)] # floats, but only copied
        at += 2 * count
        many = ints[at]
        entries.append((mark, size, source, spots, ints[at + 1:at + 1 + many]))
        at += 1 + many
    assert at == len(ints), (at, len(ints))
    return entries


def main():
    for path in sys.argv[1:]:
        cache = path + ".unwrap_cache"
        old = read(subprocess.run(["git", "show", "HEAD:./" + cache.replace("\\", "/")], capture_output=True, check=True).stdout)
        with open(cache, "rb") as file:
            new = read(file.read())
        assert len(old) == len(new) == 1 and len(old[0][4]) == len(new[0][4]), path
        (_, size, _, spots, corners), (mark, _, source, _, mine) = old[0], new[0]
        known, came, places, indices = {}, [], [], []
        for before, now in zip(corners, mine):
            key = (before, source[now])
            if key not in known:
                known[key] = len(came)
                came.append(source[now])
                places += spots[before]
            indices.append(known[key])
        words = [1, *mark, *size, len(came), *came, *places, len(indices), *indices]
        with open(cache, "wb") as file:
            file.write(struct.pack("<%di" % len(words), *words))
        print(path, size, len(spots), "->", len(came), "vertices")


if __name__ == "__main__":
    main()
