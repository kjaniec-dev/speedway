#!/usr/bin/env python3
"""Post-build patch (from the G3 spike, docs/g3/SPIKES.md) of the love.js output (love.js file) that fixes two persistence problems of the pinned love.js:

  1. Storage unavailable (indexedDB.open throws or fails): the stock code only prints the error and never removes the
     "IDBFS_sync" run dependency, so the game NEVER STARTS (stuck on 'Preparing...'). Patched: the dependency is always
     removed, the game starts with a volatile (memory-only) save directory.
  2. IDBFS is flushed only from a `beforeunload` handler, so a crash / killed kiosk browser loses everything written since
     page load. Patched: `Module.FS = FS` is exported (host page / future framework can call `Module.FS.syncfs(false, cb)`),
     `window.speedwaySync(cb)` is defined, and the save directory is flushed every 10 s (a few ms) so records survive a
     killed browser (Lua cannot call into JavaScript in this build).

  python3 tools/web/patch_persist.py build/web build/web-patched   (tools/web/build.sh does this)

Copies the input directory to the output directory and patches love.js there. Fails loudly if the expected text is not found
(pinned love.js commit c4f04e18 emits exactly this code).
"""
import shutil
import sys

MOUNT = 'FS.mount(IDBFS,{},"/home/web_user/love");'
DEP = 'if(err){Module["printErr"](err)}else{Module.removeRunDependency("IDBFS_sync")}'


def main(src, dst):
    shutil.rmtree(dst, ignore_errors=True)
    shutil.copytree(src, dst)
    path = dst + "/love.js"
    with open(path, encoding="latin-1") as f:
        text = f.read()
    for needle in (MOUNT, DEP):
        if text.count(needle) != 1:
            raise SystemExit("expected exactly one occurrence of: " + needle)
    text = text.replace(MOUNT, MOUNT + 'Module.FS=FS;window.speedwaySync=function(cb){FS.syncfs(false,function(e){if(e)Module["printErr"](e);if(cb)cb(e)})};setInterval(function(){window.speedwaySync()},10000);')
    text = text.replace(DEP, 'if(err){Module["printErr"](err)}Module.removeRunDependency("IDBFS_sync")')
    with open(path, "w", encoding="latin-1") as f:
        f.write(text)
    print("patched", path)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    main(sys.argv[1], sys.argv[2])
