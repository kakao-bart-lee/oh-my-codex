#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: sync-upstream-without-openclaw.sh [options]

Sync current branch with upstream while enforcing an OpenClaw-free tree.

Options:
  --upstream <remote>       Upstream remote name (default: upstream)
  --base <branch>           Upstream base branch (default: main)
  --branch <name>           Local branch to sync (default: current branch)
  --strategy <mode>         Sync strategy: rebase|merge (default: rebase)
  --scan-paths <paths>      Space-separated paths to scan
                            (default: "src skills scripts dist templates")
  --pattern <regex>         Regex to block (default: openclaw/OpenClaw/etc)
  --skip-build              Skip npm run build
  --skip-tests              Skip npm test
  --allow-dirty             Allow running with local uncommitted changes
  --dry-run                 Print commands without executing
  -h, --help                Show this help
USAGE
}

UPSTREAM_REMOTE="upstream"
UPSTREAM_BASE="main"
TARGET_BRANCH=""
STRATEGY="rebase"
SCAN_PATHS="src skills scripts dist templates"
PATTERN='openclaw|OpenClaw|OMC_OPENCLAW|wakeOpenClaw|configure-openclaw|OMX_OPENCLAW|OPENCLAW_REPLY'
SKIP_BUILD=0
SKIP_TESTS=0
ALLOW_DIRTY=0
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --upstream)
      UPSTREAM_REMOTE="$2"; shift 2 ;;
    --base)
      UPSTREAM_BASE="$2"; shift 2 ;;
    --branch)
      TARGET_BRANCH="$2"; shift 2 ;;
    --strategy)
      STRATEGY="$2"; shift 2 ;;
    --scan-paths)
      SCAN_PATHS="$2"; shift 2 ;;
    --pattern)
      PATTERN="$2"; shift 2 ;;
    --skip-build)
      SKIP_BUILD=1; shift ;;
    --skip-tests)
      SKIP_TESTS=1; shift ;;
    --allow-dirty)
      ALLOW_DIRTY=1; shift ;;
    --dry-run)
      DRY_RUN=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 2 ;;
  esac
done

if [[ "$STRATEGY" != "rebase" && "$STRATEGY" != "merge" ]]; then
  echo "--strategy must be rebase or merge" >&2
  exit 2
fi

run() {
  if [[ $DRY_RUN -eq 1 ]]; then
    echo "[dry-run] $*"
  else
    echo "+ $*"
    "$@"
  fi
}

if [[ -z "$TARGET_BRANCH" ]]; then
  TARGET_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
fi

if [[ $ALLOW_DIRTY -eq 0 ]]; then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "Working tree is dirty. Commit/stash changes or pass --allow-dirty." >&2
    exit 3
  fi
fi

if ! git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1; then
  echo "Remote '$UPSTREAM_REMOTE' not found. Add it first (e.g., git remote add upstream <url>)." >&2
  exit 4
fi

run git fetch "$UPSTREAM_REMOTE"
run git checkout "$TARGET_BRANCH"

if [[ "$STRATEGY" == "rebase" ]]; then
  run git rebase "$UPSTREAM_REMOTE/$UPSTREAM_BASE"
else
  run git merge --no-edit "$UPSTREAM_REMOTE/$UPSTREAM_BASE"
fi

if [[ $SKIP_BUILD -eq 0 ]]; then
  run npm run build
fi

if [[ $SKIP_TESTS -eq 0 ]]; then
  run npm test
fi

if [[ $DRY_RUN -eq 1 ]]; then
  echo "[dry-run] rg -n \"$PATTERN\" $SCAN_PATHS"
  echo "[dry-run] OpenClaw guard scan skipped (dry-run)."
  exit 0
fi

SCAN_OUTPUT=""
set +e
SCAN_OUTPUT=$(rg -n "$PATTERN" $SCAN_PATHS 2>&1)
SCAN_EXIT=$?
set -e

if [[ $SCAN_EXIT -eq 0 ]]; then
  echo "OpenClaw guard failed: blocked patterns were found:" >&2
  echo "$SCAN_OUTPUT" >&2
  exit 42
fi

if [[ $SCAN_EXIT -ne 1 ]]; then
  echo "OpenClaw guard scan errored:" >&2
  echo "$SCAN_OUTPUT" >&2
  exit $SCAN_EXIT
fi

echo "Sync completed and OpenClaw guard passed."
