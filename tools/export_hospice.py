"""Build the dedicated hospice Pages site from committed sources, leaving the main site alone."""
from pathlib import Path
from tempfile import TemporaryDirectory
import shutil
import subprocess
import zipfile

root = Path(__file__).resolve().parent.parent
out = root / "exports" / "hospice"
out.mkdir(parents=True, exist_ok=True)
files = [
    "project.godot", "export_presets.cfg", "icon.svg", "Player.tscn",
    "mouse.gd*", "player.gd*", "interaction_bus.gd*",
    "scripts/core/immersive_interactable_3d.gd*", "scenes/projection_simulator",
    "scenes/hospice_room", "assets/hospice_room/cube",
]
with TemporaryDirectory() as tmp:
    project = Path(tmp) / "project"
    archive = Path(tmp) / "source.zip"
    subprocess.run(["git", "archive", "--format=zip", "-o", archive, "HEAD", "--", *files],
                   cwd=root, check=True)
    with zipfile.ZipFile(archive) as snapshot:
        snapshot.extractall(project)
    config = project / "project.godot"
    lines = config.read_text(encoding="utf-8").splitlines()
    overrides = {
        "config/name": '"Hospice Cube"',
        "run/main_scene": '"res://scenes/hospice_room/HospiceWeb.tscn"',
        "InteractionBus": '"*res://interaction_bus.gd"',
    }
    for i, line in enumerate(lines):
        name = line.partition("=")[0]
        if name in overrides:
            lines[i] = name + "=" + overrides[name]
    config.write_text("\n".join(lines)+"\n", encoding="utf-8")
    engine = [shutil.which("godot") or "godot", "--headless", "--path", str(project)]
    subprocess.run(engine + ["--import", "--quit"], check=True)
    subprocess.run(engine + ["--export-release", "Web", str(out/"index.html")], check=True)
print(out)
