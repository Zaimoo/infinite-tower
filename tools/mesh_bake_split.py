"""Split Blender mesh shards into slim runtime metadata and full bake data.

Every shard module the Blender generators write is a Luau list of parts. Runtime code only reads each
part's metadata (name, material, colour, size, offset, MeshId); the packed vertex/index buffers are read
only by the Studio rebake path (the hydrators' edit-mode branch) and server-side fallbacks. So:

  * src/ReplicatedStorage/Assets/<Folder>/<shard>.luau   slim copy, no buffers (replicates to clients)
  * src/ServerStorage/MeshBake/<Folder>/<shard>.luau     full copy (server and Studio only)

Both files list the parts in the same order, so part N of the slim shard is part N of the bake shard.
Buffer fields sit on their own lines (`vb = {...},`, `VB = "...",`), which is what makes the split a
line filter.

Usage from a generator:
    from mesh_bake_split import write_split_shard
    write_split_shard("RunesmithMeshes", "runesmith_sanctuary", full_text)

CLI (re-split shards already in ReplicatedStorage, e.g. after a manual edit):
    python tools/mesh_bake_split.py HubPathMeshes RunesmithMeshes LeaderboardMeshes GildedAnvilMeshes
"""

from __future__ import annotations

import os
import re
import sys

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
RUNTIME_ROOT = os.path.join(REPO, "src", "ReplicatedStorage", "Assets")
BAKE_ROOT = os.path.join(REPO, "src", "ServerStorage", "MeshBake")

BUFFER_LINE = re.compile(r"^\s*(vb|nb|ub|tb|ntb|uvtb|VB|TB|Verts|Tris)\s*=\s")


def runtime_path(folder: str, shard: str) -> str:
    return os.path.join(RUNTIME_ROOT, folder, shard + ".luau")


def bake_path(folder: str, shard: str) -> str:
    return os.path.join(BAKE_ROOT, folder, shard + ".luau")


def _bake_text(folder: str, full_text: str) -> str:
    return full_text.replace(f"ReplicatedStorage/Assets/{folder}/", f"ServerStorage/MeshBake/{folder}/")


def _slim_text(folder: str, shard: str, full_text: str) -> str:
    out = [line for line in full_text.split("\n") if not BUFFER_LINE.match(line)]
    # Say where the geometry went, after the leading comment block.
    insert_at = 0
    while insert_at < len(out) and out[insert_at].startswith("--"):
        insert_at += 1
    out.insert(
        insert_at,
        f"-- Runtime metadata only: the vertex/index buffers live in ServerStorage/MeshBake/{folder}/{shard}.luau"
        " (never replicated; see tools/mesh_bake_split.py).",
    )
    return "\n".join(out)


def write_split_shard(folder: str, shard: str, full_text: str) -> tuple[int, int]:
    """Writes the slim runtime shard and the full bake shard. Returns (slim bytes, bake bytes)."""
    rpath = runtime_path(folder, shard)
    bpath = bake_path(folder, shard)
    os.makedirs(os.path.dirname(rpath), exist_ok=True)
    os.makedirs(os.path.dirname(bpath), exist_ok=True)
    bake = _bake_text(folder, full_text)
    slim = _slim_text(folder, shard, full_text)
    with open(bpath, "w", encoding="utf-8", newline="\n") as f:
        f.write(bake)
    with open(rpath, "w", encoding="utf-8", newline="\n") as f:
        f.write(slim)
    return len(slim.encode("utf-8")), len(bake.encode("utf-8"))


def resplit_folder(folder: str) -> None:
    rdir = os.path.join(RUNTIME_ROOT, folder)
    for name in sorted(os.listdir(rdir)):
        if not name.endswith(".luau"):
            continue
        shard = name[: -len(".luau")]
        with open(os.path.join(rdir, name), encoding="utf-8") as f:
            text = f.read()
        if not any(BUFFER_LINE.match(line) for line in text.split("\n")):
            # Already slim: rebuild from the bake copy instead.
            with open(bake_path(folder, shard), encoding="utf-8") as f:
                text = f.read()
        before = len(text.encode("utf-8"))
        slim, bake = write_split_shard(folder, shard, text)
        print(f"{folder}/{shard}: {before} -> runtime {slim} bytes, bake {bake} bytes")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        resplit_folder(arg)
