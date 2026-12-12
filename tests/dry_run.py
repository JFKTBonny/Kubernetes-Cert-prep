#!/usr/bin/env python3
"""Validate every complete manifest in the docs against a live cluster.

  python3 tests/dry_run.py            # uses the current kubectl context
  KUBECTL="kubectl --context kind-cert-prep" python3 tests/dry_run.py

Each ```yaml block that is a complete manifest goes through
`kubectl apply --dry-run=server`, so the API server runs schema validation and
admission on it, but nothing is created. To make that possible the script:

- creates namespaces the manifests name, and deletes them afterwards;
- applies CRDs defined in the docs for real, so custom resources in the same block
  validate, and deletes them afterwards;
- skips blocks that contain <placeholders> (for example <worker2>), and blocks whose
  API isn't served by this cluster (for example Gateway API without its CRDs). Both
  are reported as SKIP, not as failures.

Exit code 1 if any manifest is rejected.
"""
import os
import pathlib
import re
import shlex
import subprocess
import sys
import tempfile

import yaml

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from check_docs import ROOT, is_manifest, yaml_blocks  # noqa: E402

KUBECTL = shlex.split(os.environ.get("KUBECTL", "kubectl"))
SCRATCH_NS = "docs-dry-run"
PLACEHOLDER = re.compile(r"<[^<>\n]+>")


def kubectl(*args, stdin=None, check=False):
    return subprocess.run(KUBECTL + list(args), input=stdin, text=True,
                          capture_output=True, check=check)


def placeholders(text):
    """<like-this> values the reader must fill in. Ignores comments and HTML (<h1>..</h1>)."""
    code = "\n".join(line.split(" #")[0] for line in text.splitlines())
    return [m for m in PLACEHOLDER.findall(code)
            if not m.startswith("</") and f"</{m[1:].split()[0].rstrip('>')}>" not in code]


def served_kinds():
    """Set of (apiVersion, kind) the cluster serves."""
    out = kubectl("api-resources", "--no-headers", check=True).stdout
    kinds = set()
    for line in out.splitlines():
        cols = line.split()
        # NAME [SHORTNAMES] APIVERSION NAMESPACED KIND — parse from the right
        kinds.add((cols[-3], cols[-1]))
    return kinds


def main():
    blocks = []
    for md in sorted(ROOT.rglob("*.md")):
        rel = md.relative_to(ROOT)
        if any(p.startswith(".") for p in rel.parts):
            continue
        for line, text in yaml_blocks(md.read_text(encoding="utf-8").splitlines()):
            try:
                docs = [d for d in yaml.safe_load_all(text) if d is not None]
            except yaml.YAMLError:
                continue  # check_docs.py reports these
            if is_manifest(docs):
                blocks.append((f"{rel}:{line}", text, docs))

    existing_ns = set(kubectl("get", "ns", "-o", "name", check=True).stdout.split())
    wanted_ns = {SCRATCH_NS}
    crds = []
    for _, _, docs in blocks:
        for d in docs:
            ns = (d.get("metadata") or {}).get("namespace")
            if ns:
                wanted_ns.add(ns)
            if d["kind"] == "CustomResourceDefinition":
                crds.append(d)
    created_ns = sorted(n for n in wanted_ns if f"namespace/{n}" not in existing_ns)
    for ns in created_ns:
        kubectl("create", "ns", ns, check=True)

    created_crds = []
    for crd in crds:
        name = crd["metadata"]["name"]
        if kubectl("get", "crd", name).returncode != 0:
            kubectl("apply", "-f", "-", stdin=yaml.safe_dump(crd), check=True)
            created_crds.append(name)
    for name in created_crds:
        kubectl("wait", "--for=condition=Established", f"crd/{name}", "--timeout=60s", check=True)

    served = served_kinds()
    passed, skipped, failed = 0, [], []
    try:
        for where, text, docs in blocks:
            missing = sorted({f"{d['apiVersion']} {d['kind']}" for d in docs
                              if (d["apiVersion"], d["kind"]) not in served})
            if missing:
                skipped.append(f"{where}  (API not served: {', '.join(missing)})")
                continue
            ph = placeholders(text)
            if ph:
                skipped.append(f"{where}  (placeholder {ph[0]})")
                continue
            errors = []
            for d in docs:  # one at a time: only docs without a namespace get the scratch one
                ns_args = [] if (d.get("metadata") or {}).get("namespace") else ["-n", SCRATCH_NS]
                with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False) as f:
                    yaml.safe_dump(d, f)
                res = kubectl("apply", "--dry-run=server", *ns_args, "-f", f.name)
                os.unlink(f.name)
                if res.returncode != 0:
                    errors.append(res.stderr.strip())
            if errors:
                failed.append(f"{where}\n    " + "\n".join(errors).replace("\n", "\n    "))
            else:
                passed += 1
    finally:
        for name in created_crds:
            kubectl("delete", "crd", name, "--wait=false")
        for ns in created_ns:
            kubectl("delete", "ns", ns, "--wait=false")

    for s in skipped:
        print(f"SKIP  {s}")
    for f in failed:
        print(f"FAIL  {f}")
    print(f"\n{passed} passed, {len(skipped)} skipped, {len(failed)} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
