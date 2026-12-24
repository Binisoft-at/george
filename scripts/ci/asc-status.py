#!/usr/bin/env python3
"""Prints the latest App Store Connect builds of this app (processing state, TestFlight state,
platform, version, build number), the platforms on the app record, the TestFlight groups (testers
counted by state, never named), the crashes testers shared from TestFlight (an excerpt: never who,
never their comment) and the team's signing certificates. Read-only.

env: ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 (or ASC_KEY_PATH); BUNDLE_ID (default: APP_BUNDLE_ID
     from Config/Base.xcconfig). Synced from the Binisoft handbook.
"""
import json
import os
import re
import subprocess
import sys

import asc
import certificates

here = os.path.dirname(os.path.abspath(__file__))


def bundle_id():
    if os.environ.get("BUNDLE_ID"):
        return os.environ["BUNDLE_ID"]
    out = subprocess.run([sys.executable, os.path.join(here, "xcconfig.py"), "APP_BUNDLE_ID"],
                         capture_output=True, text=True, check=True)
    return out.stdout.strip()


def main():
    if not asc.has_key():
        sys.exit("ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 are needed (repository secrets).")
    bundle = bundle_id()
    apps, _ = asc.get_all("/apps", {"filter[bundleId]": bundle})
    if not apps:
        print(f"No App Store Connect app with bundle ID {bundle}. Create it first (SETUP_CHECKLIST.md, section 3).")
        sys.exit(1)
    app = apps[0]
    print(f"App: {app['attributes']['name']} ({bundle}), id {app['id']}")
    on_record = asc.platforms(app["id"])
    print("Platforms on the record: " + (", ".join(f"{p} ({', '.join(v)})" for p, v in sorted(on_record.items())) or "none")
          + ("" if "MAC_OS" in on_record else "  (an app with a Mac version needs MAC_OS: 'App Store Connect platform' workflow)"))
    result = asc.request("GET", "/builds", {
        "filter[app]": app["id"], "sort": "-uploadedDate", "limit": "10",
        "include": "preReleaseVersion,buildBetaDetail",
        "fields[preReleaseVersions]": "version,platform",
        "fields[buildBetaDetails]": "internalBuildState,externalBuildState",
    })
    included = {(i["type"], i["id"]): i["attributes"] for i in result.get("included", [])}
    print(f"\nLatest builds ({len(result['data'])}):")
    for build in result["data"]:
        a = build["attributes"]
        rel = build.get("relationships", {})
        version_ref = (rel.get("preReleaseVersion", {}).get("data") or {})
        beta_ref = (rel.get("buildBetaDetail", {}).get("data") or {})
        version = included.get(("preReleaseVersions", version_ref.get("id")), {})
        beta = included.get(("buildBetaDetails", beta_ref.get("id")), {})
        print(f"- {version.get('platform', '?'):6} {version.get('version', '?')} ({a.get('version')}) · "
              f"uploaded {(a.get('uploadedDate') or '?')[:16]} · processing {a.get('processingState')} · "
              f"TestFlight {beta.get('internalBuildState', '?')} · expired {a.get('expired')}")
    print()
    testflight_groups(app["id"], [b["id"] for b in result["data"]])
    print()
    testflight_crashes(app["id"])
    print()
    certificates.list_all()


def testflight_groups(app_id, build_ids):
    """Who can install: each TestFlight group, its testers' states (counted, never named – this
    output may be public) and which of the latest builds it has."""
    groups, _ = asc.get_all(f"/apps/{app_id}/betaGroups", {
        "fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds", "limit": "50"})
    print(f"TestFlight groups ({len(groups)}):")
    if not groups:
        print("- none – create one: SETUP_CHECKLIST 3.3")
    for group in groups:
        a = group["attributes"]
        testers, _ = asc.get_all(f"/betaGroups/{group['id']}/betaTesters", {"fields[betaTesters]": "state", "limit": "200"})
        states = {}
        for tester in testers:
            state = tester["attributes"].get("state") or "?"
            states[state] = states.get(state, 0) + 1
        builds, _ = asc.get_all(f"/betaGroups/{group['id']}/builds", {"fields[builds]": "version", "limit": "200"})
        has = sorted(b["attributes"]["version"] for b in builds if b["id"] in build_ids)
        kind = "internal" if a.get("isInternalGroup") else "external"
        print(f"- {a['name']} ({kind}{', all builds' if a.get('hasAccessToAllBuilds') else ''}): "
              f"{len(testers)} tester(s) " + (", ".join(f"{n} {s}" for s, n in sorted(states.items())) or "")
              + f" · latest builds in it: {', '.join(has) or 'none'}")


def testflight_crashes(app_id, newest=5):
    """The newest crashes testers shared from TestFlight ("Share" after a crash): when, which build,
    device and OS, and the part of the crash log that says where it crashed. This output may be
    public, so nothing that says who (email, name, comment, identifiers) is printed."""
    path = f"/apps/{app_id}/betaFeedbackCrashSubmissions"
    try:
        result = asc.request("GET", path, {
            "limit": str(newest), "sort": "-createdDate", "include": "build",
            "fields[betaFeedbackCrashSubmissions]": "createdDate,deviceModel,osVersion,appPlatform,build",
            "fields[builds]": "version",
        })
    except RuntimeError:
        try:
            # Plainer request in case a parameter isn't accepted; newest first by hand.
            result = asc.request("GET", path, {"limit": "50"})
            result["data"] = sorted(result.get("data", []), key=lambda c: c["attributes"].get("createdDate") or "",
                                    reverse=True)[:newest]
        except RuntimeError as error:
            print(f"TestFlight crashes: can't be read ({str(error)[:160]})")
            return
    builds = {i["id"]: i["attributes"].get("version", "?") for i in result.get("included", []) if i["type"] == "builds"}
    crashes = result.get("data", [])
    print(f"TestFlight crashes shared by testers (newest {newest}): {len(crashes) or 'none'}")
    for crash in crashes:
        a = crash["attributes"]
        build_ref = (crash.get("relationships", {}).get("build", {}).get("data") or {})
        print(f"- {(a.get('createdDate') or '?')[:16]} · build {builds.get(build_ref.get('id'), '?')} · "
              f"{a.get('appPlatform', '?')} · {a.get('deviceModel', '?')} · {a.get('osVersion', '?')}")
        try:
            log = asc.request("GET", f"/betaFeedbackCrashSubmissions/{crash['id']}/crashLog",
                              {"fields[betaCrashLogs]": "logText"})
            text = ((log or {}).get("data") or {}).get("attributes", {}).get("logText") or ""
        except RuntimeError as error:
            print(f"    crash log: can't be read ({str(error)[:120]})")
            continue
        for line in crash_excerpt(text):
            print("    " + line)


# Lines of a text crash log worth showing; everything else (identifiers, paths, the device's
# details) stays out.
_KEEP = re.compile(r"^(Exception Type|Exception Codes|Exception Reason|Exception Subtype|Termination Reason|"
                   r"Triggered by Thread|Crashed Thread|Application Specific Information|Version|OS Version)\s*:")


def crash_excerpt(text, frames=25):
    """Where it crashed: the exception, the reason and the crashed thread's (or the last exception's)
    frames. Reads both crash formats: JSON (.ips) and text (.crash)."""
    text = text or ""
    if not text.strip():
        return ["(empty crash log)"]
    body = None
    if text.lstrip().startswith("{"):
        # .ips: a JSON header line, then the JSON report.
        parts = text.split("\n", 1)
        for candidate in ([parts[1]] if len(parts) > 1 else []) + [text]:
            try:
                body = json.loads(candidate)
                break
            except ValueError:
                continue
    if isinstance(body, dict) and ("threads" in body or "exception" in body):
        return _ips_excerpt(body, frames)
    out, crashed, taken = [], False, 0
    for line in text.splitlines():
        stripped = line.strip()
        if _KEEP.match(stripped):
            out.append(stripped[:300])
            continue
        if re.match(r"^(Thread \d+ Crashed|Last Exception Backtrace)", stripped):
            crashed, taken = True, 0
            out.append(stripped)
            continue
        if crashed:
            if not stripped or (stripped.startswith("Thread ") and "Crashed" not in stripped):
                crashed = False
                continue
            if taken < frames:
                out.append(re.sub(r"\s+", " ", stripped)[:200])
                taken += 1
    return out or ["(no exception or crashed thread found in the log)"]


def _ips_excerpt(report, frames):
    out = []
    images = report.get("usedImages") or []

    def frame_text(frame):
        index = frame.get("imageIndex")
        image = images[index].get("name", "?") if isinstance(index, int) and 0 <= index < len(images) else "?"
        symbol = frame.get("symbol")
        where = f"{symbol} + {frame.get('symbolLocation', 0)}" if symbol else f"+{frame.get('imageOffset', '?')}"
        source = f" ({frame['sourceFile']}:{frame.get('sourceLine', '?')})" if frame.get("sourceFile") else ""
        return f"{image} {where}{source}"[:200]

    exception = report.get("exception") or {}
    if exception:
        out.append("Exception: " + " ".join(str(exception.get(k)) for k in ("type", "signal", "codes", "subtype", "message") if exception.get(k))[:300])
    termination = report.get("termination") or {}
    if termination:
        out.append("Termination: " + " ".join(str(termination.get(k)) for k in ("namespace", "code", "indicator") if termination.get(k))[:300])
    for key in ("asi", "ktriageinfo"):
        if report.get(key):
            out.append(f"{key}: " + json.dumps(report[key], ensure_ascii=False)[:300])
    last = report.get("lastExceptionBacktrace") or []
    if last:
        out.append("Last Exception Backtrace:")
        out += [frame_text(f) for f in last[:frames]]
    threads = report.get("threads") or []
    faulting = report.get("faultingThread")
    thread = next((t for t in threads if t.get("triggered")), None)
    if thread is None and isinstance(faulting, int) and 0 <= faulting < len(threads):
        thread = threads[faulting]
    if thread:
        name = thread.get("queue") or thread.get("name") or ""
        out.append(f"Crashed thread {name}:".replace("  ", " "))
        out += [frame_text(f) for f in (thread.get("frames") or [])[:frames]]
    return out or ["(no exception or crashed thread found in the log)"]


if __name__ == "__main__":
    main()
