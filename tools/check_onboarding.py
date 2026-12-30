"""Run Godot's onboarding scenarios in an isolated copy without real account keys."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
CASES = ("service_channel", "welcome", "training", "story", "save_validation", "account_recovery")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--godot", default="godot")
    cli.add_argument("--screens", action="store_true", help="Capture the rendered game screens in build/onboarding")
    args = cli.parse_args()
    with tempfile.TemporaryDirectory(prefix="company-onboarding-", ignore_cleanup_errors=True) as tmp:
        work = Path(tmp).resolve()
        for folder in ("assets", "fonts", "scripts", "scenes", "tools/scenarios"):
            shutil.copytree(ROOT / folder, work / folder, ignore=shutil.ignore_patterns("account_keys.gd*"))
        for name in ("tools/check_glyphs.gd", "default_bus_layout.tres"):
            shutil.copy2(ROOT / name, work / name)
        cache = ROOT / ".godot/imported"
        if cache.exists():
            shutil.copytree(cache, work / ".godot/imported")
        template = (ROOT / "project.godot").read_text(encoding="utf-8")
        config = work / "project.godot"

        def configure(case):
            project = template.replace('config/name="컴퍼니 디펜스"', f'config/name="{work.name}-{case}"')
            if project == template or (work / "scripts/autoload/account_keys.gd").exists():
                raise RuntimeError("Cannot isolate test profile")
            if case == "account_recovery":
                project = project.replace("res://scripts/autoload/account.gd", "res://tools/scenarios/mock_account.gd")
            if case == "service_channel":
                project += "\n[testing]\nlive_profile=true\n"
            config.write_text(project, encoding="utf-8")

        def run(case, *flags, expect=""):
            configure(case)
            profile = work / "profiles" / case
            profile.mkdir(parents=True)
            env = dict(os.environ, APPDATA=str(profile), HOME=str(profile), XDG_DATA_HOME=str(profile))
            result = subprocess.run([args.godot, "--path", str(work), *flags], cwd=work, env=env,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                    encoding="utf-8", errors="replace", timeout=300)
            log = result.stdout
            if result.returncode or "ERROR:" in log or "Assertion failed" in log or expect not in log:
                raise RuntimeError(f"{case} failed (exit {result.returncode})\n{log[-5000:]}")
            print(f"{case} OK", flush=True)

        run("import", "--headless", "--import")
        run("fonts", "--headless", "--script", "res://tools/check_glyphs.gd", expect="0 missing")
        for case in CASES:
            render = args.screens and case != "save_validation"
            display = ["--position", "5000,5000", "--disable-vsync"] if render else ["--headless"]
            out = (ROOT / "build/onboarding" if render else work / "shots") / case
            # Headless mode may run thousands of frames while the audio thread releases its last stream.
            run(case, *display, "--fixed-fps", "60", "--quit-after", "6000" if render else "60000", "--",
                f"--dev-script=res://tools/scenarios/{case}.gd", f"--dev-out={out}", expect="PASS")


if __name__ == "__main__":
    main()
