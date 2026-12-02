## Guidance

- Run `bash scripts/git-sweep.sh --dry-run` first and show the user the list before deleting anything.
- `git-sync` uses `--ff-only`; if it fails because branches diverged, stop and ask the user how to reconcile.
- Run these from inside the target repository (or `cd` there first).
