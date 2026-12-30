"""Read-only client preflight. Never reads signing credentials or account key files."""
from pathlib import Path
import configparser
import json
import sys
from tempfile import TemporaryDirectory
from package_web import package_site

ROOT = Path(__file__).resolve().parents[1]


def load(name):
    config = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
    # The global config_version line in project.godot precedes its first section.
    lines = (ROOT / name).read_text(encoding="utf8").splitlines()
    config.read_string("[header]\n" + "\n".join(line for line in lines if line.startswith("[") or "=" in line))
    return config


def main():
    project = load("project.godot")
    exports = load("export_presets.cfg")
    version = project["application"]["config/version"]
    store = next(name for name in exports.sections() if exports[name].get("name") == '"Android-Store"')
    options = exports[store + ".options"]
    flags = {s.strip() for s in exports[store]["custom_features"].strip('"').split(",")}
    rules = json.loads((ROOT / "database.rules.json").read_text())
    rank = rules["rules"]["leaderboards"]
    addon = ROOT / "addons/company_google"
    with TemporaryDirectory() as tmp:
        package_site(Path(tmp))
        documents = all((Path(tmp) / f"site/{page}.html").stat().st_size > 0
                        for page in ("privacy", "terms", "delete", "support", "operations"))
    checks = {
        "Android AAB / Gradle": options["gradle_build/use_gradle_build"] == "true" and options["gradle_build/export_format"] == "1",
        "Android version": options["version/name"] == version and int(options["version/code"]) > 0,
        "Test-only perks excluded": "rich_start" not in flags,
        "Policy assets": "assets/data/*.json" in exports[store]["include_filter"] and (ROOT / "assets/data/policies.json").is_file(),
        "Public site documents": documents,
        "RTDB rules match": rules == json.loads((ROOT / "database.rules.console.json").read_text()),
        "Server-only leaderboard writes": rank["weekly"]["$week"]["$uid"][".write"] is False and rank["endless"]["$uid"][".write"] is False,
    }
    pending = {
        "Android signing properties present": (ROOT.parent / "keys/release.properties").is_file(),
        "Android Google plugin installed": all((addon / name).is_file() for name in
            ("plugin.cfg","plugin.gd","maven.txt","company-google-debug.aar","company-google-release.aar")),
        "Android Google plugin enabled": "company_google/plugin.cfg" in project.get("editor_plugins","enabled",fallback=""),
        "Production channel selected": "live_service" in flags,
        "Production Firebase settings present": all(project.get("live", k, fallback="").strip('" ') for k in
            ("firebase_project","firebase_api_key","web_client_id")) and
            project.get("live", "firebase_project", fallback="").strip('"') != "company-defense",
        "iOS export environment": sys.platform == "darwin",
    }
    for label, passed in checks.items():
        print("OK" if passed else "FAIL", label)
    for label, passed in pending.items():
        print("PRESENT" if passed else "PENDING", label)
    return int(not all(checks.values()) or ("--require-production" in sys.argv and not all(pending.values())))


if __name__ == "__main__":
    raise SystemExit(main())
