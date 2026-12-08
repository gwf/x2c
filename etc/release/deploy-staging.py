#!/usr/bin/env python3
"""Commit one complete generated site with compare-and-swap, then deploy it."""
import argparse
import base64
import hashlib
import json
import re
import sys
from pathlib import Path
import subprocess
import tarfile
import tempfile
import time


def api(path, method="GET", data=None):
    command = ["gh", "api", path, "--method", method]
    if data is not None:
        command += ["--input", "-"]
    # Reading or writing a content-addressed Git object is safe to repeat.
    retryable = method == "GET" or (method == "POST" and "/git/" in path)
    for attempt in range(4):
        result = subprocess.run(command, input=json.dumps(data) if data is not None else None,
                                text=True, capture_output=True)
        if result.returncode == 0:
            return json.loads(result.stdout) if result.stdout.strip() else None
        print(result.stderr, file=sys.stderr, end="")
        transient = re.search(r"HTTP (?:408|429|500|502|503|504)\b|"
                              r"connection reset|i/o timeout|TLS handshake timeout", result.stderr)
        if not retryable or not transient or attempt == 3:
            result.check_returncode()
        time.sleep(2 ** attempt)


def git_blob_sha(data):
    header = f"blob {len(data)}\0".encode()
    return hashlib.sha1(header + data).hexdigest()


def build_tree(prefix, directory, existing_blobs):
    entries = []
    for child in sorted(directory.iterdir()):
        if child.is_dir():
            sha = build_tree(prefix, child, existing_blobs)
            if sha is not None:
                entries.append({"path": child.name, "mode": "040000",
                                "type": "tree", "sha": sha})
        elif child.is_file():
            data = child.read_bytes()
            sha = git_blob_sha(data)
            if sha not in existing_blobs:
                sha = api(f"{prefix}/git/blobs", "POST", {
                    "content": base64.b64encode(data).decode(),
                    "encoding": "base64"})["sha"]
                existing_blobs.add(sha)
            entries.append({"path": child.name, "mode": "100644",
                            "type": "blob", "sha": sha})
    if not entries:
        return None
    return api(f"{prefix}/git/trees", "POST", {"tree": entries})["sha"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--candidate", type=Path)
    source.add_argument("--site-archive", type=Path,
                        help="prepared website-only archive retaining staged release files")
    parser.add_argument("--expected-output", required=True)
    parser.add_argument("--repository", default="gwf/x2c-staging")
    args = parser.parse_args()
    if args.repository != "gwf/x2c-staging":
        parser.error("deployment target must be gwf/x2c-staging")
    prefix = f"repos/{args.repository}"
    head = api(f"{prefix}/git/ref/heads/main")["object"]["sha"]
    if head != args.expected_output:
        raise RuntimeError("staging changed since selection; select current output explicitly")
    commit = api(f"{prefix}/git/commits/{head}")
    old_tree = api(f"{prefix}/git/trees/{commit['tree']['sha']}")["tree"]
    archive = (args.candidate / "site-staging.tar.gz"
               if args.candidate else args.site_archive)
    # The caller verifies manifest/site receipts using the trusted helper first.
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        with tarfile.open(archive, "r:gz") as tar:
            for member in tar.getmembers():
                path = Path(member.name)
                if path.is_absolute() or ".." in path.parts or not (member.isfile() or member.isdir()):
                    raise RuntimeError(f"unsafe site member: {member.name}")
            tar.extractall(root, filter="data")
        # The site helper writes paths relative to the site root.
        required = ["index.html", "release-candidate.json", "x2c-version.txt",
                    "packages/index.txt"]
        if any(not (root / path).is_file() for path in required):
            raise RuntimeError("incomplete staging site archive")
        (root / "CNAME").write_text("staging.x2c-lang.dev\n")
        existing_blobs = set()
        old_public = next((entry["sha"] for entry in old_tree
                           if entry["path"] == "public" and entry["type"] == "tree"), None)
        if old_public:
            for entry in api(f"{prefix}/git/trees/{old_public}?recursive=1")["tree"]:
                if entry["type"] == "blob":
                    existing_blobs.add(entry["sha"])
        # Build trees bottom-up so no single /git/trees request hits GitHub's
        # nested-tree size timeout (HTTP 422).
        site_tree_sha = build_tree(prefix, root, existing_blobs)
        if site_tree_sha is None:
            raise RuntimeError("empty staging site archive")
    # Replace public as a whole; preserve the minimal workflow and repo files.
    tree = [{key: entry[key] for key in ("path", "mode", "type", "sha")}
            for entry in old_tree if entry["path"] != "public"]
    tree.append({"path": "public", "mode": "040000", "type": "tree",
                 "sha": site_tree_sha})
    new_tree = api(f"{prefix}/git/trees", "POST", {"tree": tree})
    new_commit = api(f"{prefix}/git/commits", "POST", {
        "message": "deploy selected x2c staging output", "tree": new_tree["sha"],
        "parents": [head]})["sha"]
    # A concurrent commit makes this non-fast-forward, and GitHub rejects it.
    api(f"{prefix}/git/refs/heads/main", "PATCH", {"sha": new_commit, "force": False})
    receipt = {"previous_output": head, "output_sha": new_commit,
               "site_sha256": hashlib.sha256(archive.read_bytes()).hexdigest(),
               "state": "output-committed"}
    receipt_path = archive.parent / "staging-deployment.json"
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
    api(f"{prefix}/actions/workflows/pages.yml/dispatches", "POST", {
        "ref": "main", "inputs": {"output_sha": new_commit}})
    # Hold the source workflow's destination concurrency lock through deployment.
    for _ in range(120):
        runs = api(f"{prefix}/actions/workflows/pages.yml/runs?event=workflow_dispatch&per_page=100")
        matching = [run for run in runs["workflow_runs"]
                    if run["display_title"] == f"staging {new_commit}"]
        if matching:
            run = matching[0]
            receipt.update(run_url=run["html_url"], run_id=run["id"])
            if run["status"] == "completed":
                receipt["state"] = run["conclusion"]
                receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
                if run["conclusion"] != "success":
                    raise RuntimeError(f"staging deployment failed: {run['html_url']}")
                print(json.dumps(receipt))
                return
        time.sleep(10)
    receipt["state"] = "deployment-timeout"
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
    raise RuntimeError("deployment timeout; inspect recorded commit/run before retry")


if __name__ == "__main__":
    main()
