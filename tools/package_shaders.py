"""Package the standalone shaders and their third-party notices reproducibly."""
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

root = Path(__file__).resolve().parents[1]
shaders = sorted((root / "shaders").glob("*.glsl"))
if [path.name[:2] for path in shaders] != [f"{n:02}" for n in range(1, 51)]:
    raise ValueError("Expected one GLSL file for each of the 50 experiments")

output = root / "downloads" / "kinetic-atlas-glsl.zip"
output.parent.mkdir(exist_ok=True)
with ZipFile(output, "w") as archive:
    for path in [*shaders, *sorted((root / "licenses").glob("*"))]:
        entry = ZipInfo(path.relative_to(root).as_posix())
        entry.external_attr = 0o100644 << 16
        archive.writestr(entry, path.read_bytes(), compress_type=ZIP_DEFLATED)
print(f"Packed {len(shaders)} shaders in {output.name}")
