#!/usr/bin/env python3
"""Sucht den Commit für einen Build: in main, und die ganze Suite („Alles“ in ci.yml) war auf genau diesem Stand grün.

Aufruf: scripts/green-commit.py [Commit]. Ohne Angabe der neueste passende. Braucht die volle Historie und gh.
Ausgabe: commit=<SHA>, alles für Menschen geht nach stderr.

Aufruf: scripts/green-commit.py --untested <Commit>. Gibt full=true und engines=true aus, wenn die ganze Suite auf diesem Stand noch nie lief.
Rot zählt als gelaufen: Derselbe Stand noch einmal bringt nichts Neues, fehlte nur ein Mac, genügen die fehlgeschlagenen Jobs.
"""
import json
import os
import subprocess
import sys

REPOSITORY = os.environ.get("GITHUB_REPOSITORY", "juwues/chessnut-companion")


def is_full(run, jobs):
    """Nach der Auswahl heißt „Alles“ je Teil anders, beim Überspringen bleibt ein einziger Job übrig."""
    return (run["event"] in ("schedule", "workflow_dispatch") and run["head_branch"] == "main"
            and any(job["name"].startswith("Alles (") and job["conclusion"] != "skipped" for job in jobs))


def is_full_and_green(run, jobs):
    """Ein Lauf mit ausgewählten Tests ist auch grün, überspringt aber „Alles“. Läufe zu Pull-Requests zählen nie:
    Ein fremder Zweig kann ebenfalls main heißen."""
    return (run["event"] in ("schedule", "workflow_dispatch") and run["head_branch"] == "main"
            and run["conclusion"] == "success"
            and any(job["name"].startswith("Alles (") and job["conclusion"] == "success" for job in jobs))


def choose(wanted, history, green):
    """history: Commits in main, neueste zuerst. green: Funktion von Commit nach bool."""
    if not wanted:
        return next((commit for commit in history if green(commit)), None)
    matches = [commit for commit in history if commit.startswith(wanted)] if len(wanted) >= 7 else []
    return matches[0] if len(matches) == 1 and green(matches[0]) else None


def api(path):
    return json.loads(subprocess.run(["gh", "api", f"repos/{REPOSITORY}/{path}"], check=True, capture_output=True, text=True).stdout)


def is_untested(commit):
    """Ein Lauf, der noch wartet oder gerade auswählt, hat „Alles“ noch nicht: Er zählt nicht, und concurrency hält geplante Läufe auseinander."""
    runs = api(f"actions/workflows/ci.yml/runs?branch=main&head_sha={commit}&per_page=100")["workflow_runs"]
    return not any(is_full(run, api(f"actions/runs/{run['id']}/jobs?per_page=100")["jobs"]) for run in runs)


def main(wanted):
    history = subprocess.run(["git", "rev-list", "--first-parent", "origin/main"], check=True, capture_output=True, text=True).stdout.split()
    runs = {}
    for event in ("schedule", "workflow_dispatch"):
        found = api(f"actions/workflows/ci.yml/runs?branch=main&status=success&event={event}&per_page=100")
        for run in found["workflow_runs"]:
            runs.setdefault(run["head_sha"], []).append(run)

    def green(commit):
        return any(is_full_and_green(run, api(f"actions/runs/{run['id']}/jobs?per_page=100")["jobs"]) for run in runs.get(commit, []))

    commit = choose(wanted, history, green)
    if not commit:
        sys.exit(f"::error::{wanted} liegt nicht in main, oder die ganze Suite war darauf nicht grün." if wanted else
                 "::error::Kein Stand in main ist mit der ganzen Suite grün. Erst „Prüfung“ auf main ohne Angabe von Tests starten.")
    title = subprocess.run(["git", "log", "-1", "--format=%h %s (%cd)", "--date=iso", commit], check=True, capture_output=True, text=True).stdout.strip()
    print(f"Stand: {title}, danach kamen {history.index(commit)} weitere Übernahmen in main.", file=sys.stderr)
    print(f"commit={commit}")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--untested"]:
        if is_untested(sys.argv[2]):
            print("full=true\nengines=true")
    else:
        main(sys.argv[1].strip() if len(sys.argv) > 1 else "")
