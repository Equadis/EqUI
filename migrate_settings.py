#!/usr/bin/env python3
"""Carry saved settings from the old addons to EqUI / EqDB / EqMaps.

WoW keeps each addon's saved variables in a file named after the addon, so
renaming an addon starts it with nothing. This copies, never moves:

  SavedVariables\\EquadisClassicOverhaul.lua  ->  EqUI.lua   (EquadisClassicOverhaulDB)
                                              ->  EqDB.lua   (AtlasCFMOptions)
  <char>\\SavedVariables\\EquadisClassicOverhaul.lua -> EqDB.lua (AtlasCFMCharDB, AtlasLootCharDB)
  SavedVariables\\OpenMap-Octo.lua            ->  EqMaps.lua (OpenMapOcto*: copied whole)

A file that already exists at the destination is never touched, and the
originals are never changed, so it is safe to run twice and safe to undo
(delete the new files). Run it with WoW closed.

    python migrate_settings.py            # shows what it would do
    python migrate_settings.py --apply    # does it
    python migrate_settings.py --wtf D:\\Octowow\\WTF --apply
"""
import os, re, subprocess, sys

HEAD = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=")


def blocks(text):
    """Top-level assignments of a saved-variables file, by name (column 0 only)."""
    out, name, buf = {}, None, []
    for line in text.splitlines(True):
        m = HEAD.match(line)
        if m:
            if name:
                out[name] = "".join(buf)
            name, buf = m.group(1), [line]
        elif name:
            buf.append(line)
    if name:
        out[name] = "".join(buf)
    return out


def pick(text, names):
    got = blocks(text)
    chosen = [got[n] for n in names if n in got]
    return "".join(c if c.endswith("\n") else c + "\n" for c in chosen)


def wow_running():
    try:
        out = subprocess.run(["tasklist"], capture_output=True, text=True).stdout.lower()
        return "wow.exe" in out
    except Exception:
        return False


def read(path):
    with open(path, "rb") as h:
        return h.read().decode("utf-8", "surrogateescape")


def write(path, text):
    with open(path, "wb") as h:
        h.write(text.encode("utf-8", "surrogateescape"))


def main(argv):
    apply = "--apply" in argv
    wtf = None
    if "--wtf" in argv:
        wtf = argv[argv.index("--wtf") + 1]
    if not wtf:
        here = os.path.dirname(os.path.abspath(__file__))
        wtf = os.path.normpath(os.path.join(here, "..", "..", "..", "WTF"))
    if not os.path.isdir(os.path.join(wtf, "Account")):
        print("no WTF\\Account under", wtf, "- pass --wtf <folder>")
        return 2
    if apply and wow_running() and "--even-if-running" not in argv:
        print("WoW is running. Close it first: the old addon's file is rewritten at logout,")
        print("so copying now would carry yesterday's settings.")
        return 2

    plan = []
    for dp, dn, fn in os.walk(os.path.join(wtf, "Account")):
        if os.path.basename(dp) != "SavedVariables":
            continue
        # account level: ...\Account\<ACC>\SavedVariables ; character: ...\<ACC>\<Realm>\<Char>\SavedVariables
        account_level = os.path.dirname(os.path.dirname(dp)) == os.path.join(wtf, "Account")
        if "EquadisClassicOverhaul.lua" in fn:
            src = os.path.join(dp, "EquadisClassicOverhaul.lua")
            text = read(src)
            if account_level:
                plan.append((src, os.path.join(dp, "EqUI.lua"), pick(text, ["EquadisClassicOverhaulDB"])))
                plan.append((src, os.path.join(dp, "EqDB.lua"), pick(text, ["AtlasCFMOptions"])))
            else:
                plan.append((src, os.path.join(dp, "EqDB.lua"), pick(text, ["AtlasCFMCharDB", "AtlasLootCharDB"])))
        if "OpenMap-Octo.lua" in fn:
            src = os.path.join(dp, "OpenMap-Octo.lua")
            plan.append((src, os.path.join(dp, "EqMaps.lua"), read(src)))

    made = skipped = empty = 0
    for src, dst, body in plan:
        rel = os.path.relpath(dst, wtf)
        if os.path.exists(dst):
            print("keep   ", rel, "(already there)")
            skipped += 1
        elif not body.strip():
            print("nothing", rel, "(no matching variables in the old file)")
            empty += 1
        else:
            print("write  " if apply else "would  ", rel, "(%d bytes)" % len(body))
            if apply:
                write(dst, body)
            made += 1
    print("%s: %d new, %d already present, %d with nothing to carry" %
          ("done" if apply else "dry run", made, skipped, empty))
    if not apply and made:
        print("run again with --apply to write them")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
