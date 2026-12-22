#!/usr/bin/env bash
# Runs the full test suite on GitHub for the current branch, waits, and prints
# the new failures. It pushes nothing: push the branch first.
#
#   scripts/ci_tests.sh              start a run for the pushed branch
#   scripts/ci_tests.sh --run <id>   wait for a run that already exists
#
# Exit code: 0 no new failures, 1 new failures or an incomplete run,
# 2 no answer (not pushed, cancelled, GitHub unreachable).
set -uo pipefail

# A function, so that editing this file while it waits does not break it.
main() {
cd "$(dirname "$0")/.." || exit 2

workflow=tests.yml
wait_minutes=60

no_answer() {
  echo "NO ANSWER: $*" >&2
  exit 2
}

command -v gh >/dev/null || no_answer "the GitHub CLI (gh) is not installed."
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner) || no_answer "cannot reach GitHub."

run=""
case "${1:-}" in
  --run)
    run=${2:-}
    [[ $run =~ ^[0-9]+$ ]] || no_answer "usage: scripts/ci_tests.sh [--run <id>]"
    ;;
  "") ;;
  *) no_answer "usage: scripts/ci_tests.sh [--run <id>]" ;;
esac

if [ -z "$run" ]; then
  branch=$(git symbolic-ref --quiet --short HEAD) || no_answer "no branch is checked out."
  head=$(git rev-parse HEAD)
  remote=$(git ls-remote origin "refs/heads/$branch") || no_answer "cannot reach GitHub."
  if [ "${remote%%[[:space:]]*}" != "$head" ]; then
    no_answer "$branch on GitHub is not at your commit ${head:0:9}. Push it first: git push origin HEAD:refs/heads/$branch"
  fi
  [ -z "$(git status --porcelain)" ] || echo "Note: uncommitted changes are not part of this run." >&2

  request="$(date +%s)-$$"
  gh workflow run "$workflow" --repo "$repo" --ref "$branch" -f "request_id=$request" >/dev/null ||
    no_answer "the run did not start. If this branch has no .github/workflows/$workflow, rebase it on origin/stable."
  for _ in {1..30}; do
    sleep 4
    run=$(gh run list --repo "$repo" --workflow "$workflow" --branch "$branch" --event workflow_dispatch --limit 20 \
      --json databaseId,displayTitle --jq ".[] | select(.displayTitle | endswith(\" $request\")) | .databaseId" 2>/dev/null)
    [ -n "$run" ] && break
  done
  [ -n "$run" ] || no_answer "the run was requested but did not appear. Look at https://github.com/$repo/actions/workflows/$workflow"
fi

url="https://github.com/$repo/actions/runs/$run"
name=$(gh run view "$run" --repo "$repo" --json workflowName --jq .workflowName) || no_answer "cannot read run $run."
[ "$name" = Tests ] || no_answer "run $run is \"$name\", not Tests."
echo "Run: $url"
echo "To wait again later: scripts/ci_tests.sh --run $run"

state=""
progress=""
deadline=$((SECONDS + wait_minutes * 60))
while [ $SECONDS -lt $deadline ]; do
  # An unreachable GitHub is retried until the deadline.
  if state=$(gh run view "$run" --repo "$repo" --json status,conclusion,headSha --jq '[.status, .conclusion, .headSha] | join(" ")' 2>/dev/null); then
    [[ $state == completed* ]] && break
    jobs=$(gh run view "$run" --repo "$repo" --json jobs \
      --jq '[.jobs[] | select(.name | startswith("Shard"))] | "\(map(select(.status == "completed")) | length) shards done, \(map(select(.status == "in_progress")) | length) running, \(map(select(.status == "queued")) | length) queued on GitHub"' 2>/dev/null)
  else
    jobs="GitHub is unreachable, trying again"
  fi
  if [ -n "$jobs" ] && [ "$jobs" != "$progress" ]; then
    progress=$jobs
    echo "$(date +%H:%M) $jobs"
  fi
  sleep 20
done
read -r status conclusion sha <<<"$state"
[ "${status:-}" = completed ] || no_answer "no result after $wait_minutes minutes: $url"
[ "$conclusion" != cancelled ] || no_answer "the run was cancelled, usually by a newer run of the same branch: $url"
if [ -n "${head:-}" ] && [ "$sha" != "$head" ]; then
  no_answer "the run tested ${sha:0:9}, not your commit ${head:0:9}, because the branch moved."
fi

folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
echo
if gh run download "$run" --repo "$repo" --name result --dir "$folder" 2>/dev/null; then
  cat "$folder/summary.txt"
  # Someone else's failure on stable is still a failure, but not this branch's.
  if [ -s "$folder/new_failures.txt" ]; then
    stable=$(gh run list --repo "$repo" --workflow "$workflow" --branch stable --event push --status completed --limit 20 \
      --json databaseId,conclusion --jq '[.[] | select(.conclusion != "cancelled")][0].databaseId // empty' 2>/dev/null)
    if [ -n "$stable" ] && [ "$stable" != "$run" ] &&
      gh run download "$stable" --repo "$repo" --name result --dir "$folder/stable" 2>/dev/null; then
      shared=$(grep -Fxf "$folder/new_failures.txt" "$folder/stable/new_failures.txt")
      [ -z "$shared" ] || printf '\nAlready failing on stable (run %s), so not caused by this branch alone:\n%s\n' "$stable" "$shared"
    fi
  fi
elif [ "$conclusion" = success ]; then
  no_answer "the run passed, but its result could not be downloaded: $url"
else
  echo "FAILED: the run ended without a result ($conclusion). Open the link to see which job broke."
fi
echo
echo "Commit ${sha:0:9}: $url"
[ "$sha" = "$(git rev-parse HEAD)" ] || echo "NOTE: that is not your current commit, $(git rev-parse --short=9 HEAD)."
[ "$conclusion" = success ]
}

main "$@"
exit
