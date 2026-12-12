#!/usr/bin/env python3
"""Static checks for the Markdown in this repo.

  python3 tests/check_docs.py                 # parse every ```yaml block, check relative links
  python3 tests/check_docs.py --extract DIR   # also write each complete manifest to DIR/

A "complete manifest" is a YAML block whose every document is a Kubernetes object
(has apiVersion and kind; Kustomization files don't count).
Fragments (a pod spec excerpt, a values snippet) are only parsed, not extracted.
tests/dry_run.py feeds the extracted manifests to `kubectl apply --dry-run=server`.

Needs PyYAML (`pip install pyyaml`). Exit code 1 if anything is broken.
"""
import argparse
import pathlib
import re
import sys

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
FENCE = re.compile(r"^```(\w*)\s*$")
LINK = re.compile(r"\]\(([^)#\s]+)(?:#[^)]*)?\)")


def yaml_blocks(lines):
    """Yield (first_line_number, text) for each ```yaml fenced block."""
    i = 0
    while i < len(lines):
        m = FENCE.match(lines[i])
        if m:
            lang, start = m.group(1), i + 1
            end = start
            while end < len(lines) and not lines[end].startswith("```"):
                end += 1
            if lang == "yaml":
                yield start + 1, "\n".join(lines[start:end])
            i = end
        i += 1


def is_manifest(docs):
    """True if every document is a Kubernetes object (Kustomization files are not)."""
    return bool(docs) and all(
        isinstance(d, dict) and "apiVersion" in d and "kind" in d
        and not str(d["apiVersion"]).startswith("kustomize.config.k8s.io/")
        for d in docs
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--extract", metavar="DIR", help="write complete manifests here")
    args = ap.parse_args()
    out = pathlib.Path(args.extract) if args.extract else None
    if out:
        out.mkdir(parents=True, exist_ok=True)

    errors = full = fragments = 0
    for md in sorted(ROOT.rglob("*.md")):
        if any(part.startswith(".") for part in md.relative_to(ROOT).parts):
            continue
        rel = md.relative_to(ROOT)
        text = md.read_text(encoding="utf-8")

        for line, block in yaml_blocks(text.splitlines()):
            try:
                docs = [d for d in yaml.safe_load_all(block) if d is not None]
            except yaml.YAMLError as exc:
                errors += 1
                print(f"YAML  {rel}:{line}: {str(exc).splitlines()[0]}")
                continue
            if is_manifest(docs):
                full += 1
                if out:
                    name = f"{str(rel).replace('/', '__')[:-3]}__L{line}.yaml"
                    (out / name).write_text(block + "\n", encoding="utf-8")
            else:
                fragments += 1

        for m in LINK.finditer(text):
            target = m.group(1)
            if re.match(r"^[a-z]+:", target):
                continue
            if not (md.parent / target).exists():
                errors += 1
                print(f"LINK  {rel}: {target}")

    print(f"{full} complete manifests, {fragments} fragments, {errors} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
