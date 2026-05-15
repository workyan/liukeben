from pathlib import Path
import shutil
import subprocess


OUT_DIR = Path(__file__).resolve().parents[1] / "assets" / "icon"
SVG_PATH = OUT_DIR / "app-icon.svg"
PNG_PATH = OUT_DIR / "app-icon-1024.png"
PREVIEW_PATH = OUT_DIR / "app-icon-preview-512.png"


def run(*args: str) -> None:
    subprocess.run(args, check=True)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    qlmanage = shutil.which("qlmanage")
    sips = shutil.which("sips")
    if not qlmanage or not sips:
        raise SystemExit("qlmanage and sips are required")

    run(qlmanage, "-t", "-s", "1024", "-o", str(OUT_DIR), str(SVG_PATH))

    generated = OUT_DIR / f"{SVG_PATH.name}.png"
    if not generated.exists():
        raise SystemExit(f"Expected rendered PNG at {generated}")

    generated.replace(PNG_PATH)
    run(sips, "-z", "512", "512", str(PNG_PATH), "--out", str(PREVIEW_PATH))


if __name__ == "__main__":
    main()
