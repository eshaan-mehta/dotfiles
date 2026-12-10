#!/usr/bin/env python3
"""Save and restore the settings of apps that keep them in macOS preferences.

These apps have no config file to symlink, so the settings are copied into
config/app-prefs/<domain>.plist and written back with `defaults import`.

  app-prefs.py export            Copy the listed keys from this machine into config/app-prefs/.
  app-prefs.py state <domain>    Print "same", "differs" or "absent", then the app's name.
  app-prefs.py import <domain>   Write the saved keys into the app's preferences.

The copies are not live. Run `export` after changing a setting in one of the apps.

Only the keys matched in APPS are saved. The rest of each domain is state that
should not move between machines, or should not be in a public repo: window
positions, update timestamps, usage counters, onboarding flags, session ids and
licence details. Rex's server and tailnet settings are left out on purpose,
because they decide who can reach the machine and should be turned on by hand.
"""

import fnmatch
import os
import plistlib
import subprocess
import sys

SAVED_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "config", "app-prefs")

APPS = {
    "com.MrKai77.Loop": {
        "name": "Loop",
        "process": "Loop",
        # Loop only writes the settings that differ from its defaults, so every
        # key is taken. patchesApplied is the format version of the other keys,
        # and timesLooped unlocks the app icon that currentIcon selects.
        "include": ["*"],
        "exclude": ["*__DEFAULTS__synchronizeTimestamp", "lastUsedAccentColor*", "NSWindow Frame*", "SU*"],
    },
    "com.superultra.Homerow": {
        "name": "Homerow",
        "process": "Homerow",
        "include": [
            "KeyboardShortcuts_*",
            "auto-switch-input-source-id",
            "chain-clicks",
            "dash-speed-multiplier",
            "enable-hyper-key",
            "label-characters",
            "map-arrow-keys-to-scroll",
            "non-search-shortcut",
            "scroll-keys",
            "scroll-px-per-ms",
            # Marks the shortcut keys above as already in the current format.
            "shortcuts-migrated-v1",
            "theme-id",
            "use-search-predicate",
        ],
        "exclude": [],
    },
    "com.pilotmoon.scroll-reverser": {
        "name": "Scroll Reverser",
        "process": "Scroll Reverser",
        "include": ["InvertScrollingOn", "Reverse*", "ShowDiscreteScrollOptions"],
        "exclude": [],
    },
    "com.superlogical.rex": {
        "name": "Rex",
        "process": "Rex",
        "include": [
            "Workspace.activityGrouping",
            "Workspace.appIcon",
            "Workspace.cursorShader",
            "Workspace.cursorShadersEnabled",
            "Workspace.customThemes",
            "Workspace.darkThemeID",
            "Workspace.interfaceStyle",
            "Workspace.lightThemeID",
            "Workspace.paneDensity",
            "Workspace.paneHeaderVisibility",
            "Workspace.showsPaneHeaders",
            "Workspace.sidebarCollapsed",
            "Workspace.sidebarPosition",
            "Workspace.tabBarEdge",
            "Workspace.tabIconTintMode",
            "Workspace.tabStyle",
            "Workspace.terminalSmoothScrolling",
            "rex.agents.names-sessions",
        ],
        "exclude": [],
    },
}


def saved_path(domain):
    return os.path.join(SAVED_DIR, domain + ".plist")


def read_domain(domain):
    """Every key the domain has on this machine, or {} if it has none."""
    out = subprocess.run(["defaults", "export", domain, "-"], capture_output=True)
    if out.returncode != 0 or not out.stdout.strip():
        return {}
    return plistlib.loads(out.stdout)


def wanted(domain, key):
    app = APPS[domain]
    if any(fnmatch.fnmatchcase(key, p) for p in app["exclude"]):
        return False
    return any(fnmatch.fnmatchcase(key, p) for p in app["include"])


def read_saved(domain):
    with open(saved_path(domain), "rb") as f:
        return plistlib.load(f)


def is_running(domain):
    name = APPS[domain]["process"]
    return subprocess.run(["pgrep", "-x", name], capture_output=True).returncode == 0


def cmd_export():
    os.makedirs(SAVED_DIR, exist_ok=True)
    for domain, app in APPS.items():
        current = {k: v for k, v in read_domain(domain).items() if wanted(domain, k)}
        if not current:
            print(f"{app['name']}: no settings on this machine, nothing saved")
            continue
        data = plistlib.dumps(current, fmt=plistlib.FMT_XML, sort_keys=True)
        path = saved_path(domain)
        old = None
        if os.path.exists(path):
            with open(path, "rb") as f:
                old = f.read()
        if old == data:
            print(f"{app['name']}: unchanged ({len(current)} keys)")
            continue
        with open(path, "wb") as f:
            f.write(data)
        print(f"{app['name']}: saved {len(current)} keys to {os.path.relpath(path)}")
    return 0


def state_of(domain):
    saved = read_saved(domain)
    current = read_domain(domain)
    if not any(k in current for k in saved):
        return "absent"
    if all(k in current and current[k] == v for k, v in saved.items()):
        return "same"
    return "differs"


def cmd_state(domain):
    print(state_of(domain), APPS[domain]["name"])
    return 0


def cmd_import(domain):
    name = APPS[domain]["name"]
    subprocess.run(["defaults", "import", domain, saved_path(domain)], check=True)
    print(f"{name}: applied {len(read_saved(domain))} saved settings")
    if is_running(domain):
        print(f"{name} is running. Quit and reopen it to load the settings; changing a")
        print("setting in the app before that can write the old values back.")
    return 0


def main(argv):
    if len(argv) == 2 and argv[1] == "export":
        return cmd_export()
    if len(argv) == 3 and argv[1] in ("state", "import"):
        domain = argv[2]
        if domain not in APPS:
            print(f"unknown domain {domain}; known: {', '.join(APPS)}", file=sys.stderr)
            return 2
        if not os.path.exists(saved_path(domain)):
            print(f"no saved settings at {saved_path(domain)}; run `export` first", file=sys.stderr)
            return 2
        return cmd_state(domain) if argv[1] == "state" else cmd_import(domain)
    print(__doc__.strip(), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
