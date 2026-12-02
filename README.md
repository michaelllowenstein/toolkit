# tk — a personal toolkit that compiles into LLM skills

`tk` is a small bash framework for building a library of daily-use CLI tools and
workflows, one at a time. Each tool stays distinct and runs on its own. You can then
pick any tools, or groups of them, as members of a parent skill. `tk` compiles that
skill into an Agent Skill folder (`SKILL.md` plus bundled `scripts/`) that Claude
or another LLM agent can use.

```
alias / one-liner / script ──► tool (tools/<name>.sh) ──► workflow (chain of tools)
                                        │
                     skill members: tools, tag:<tag>, workflows (+ their deps)
                                        ▼
                     dist/skills/<skill>/SKILL.md + scripts/*.sh  (+ .zip)
```

Pure bash (3.2+, so stock macOS works) and standard Unix tools. It has no dependencies.
`fzf` (interactive picking), `zip` and `shellcheck` are used if you have them.

## Install

```bash
./install.sh --completion          # links tk into ~/.local/bin, adds bash completion
tk init --examples                 # optional: 5 sample tools + a sample skill
tests/run.sh                       # 43 end-to-end checks in a throwaway library
```

By default your library lives in this same folder (`TK_HOME` = repo root), so you
can `git init` the whole thing and version your tools. Set `TK_HOME=~/somewhere` to
keep the library separate from the framework code.

## Layout

```
bin/tk                 dispatcher (auto-loads lib/cmd_*.sh and commands/*.sh)
lib/                   built-in commands: core.sh, cmd_tools.sh, cmd_skill.sh, cmd_misc.sh
templates/             tool.sh.tmpl  workflow.sh.tmpl  SKILL.md.tmpl  notes.md.tmpl  command.sh.tmpl
tools/<name>.sh        YOUR tools: one self-contained script each
skills/<name>/         YOUR skill definitions: skill.conf, members, notes.md
commands/<name>.sh     YOUR extra tk subcommands (tk extend <name>)
dist/skills/           build output (git-ignored)
```

To customize a template, copy it into `$TK_HOME/templates/` and edit it. Files there
take priority over the shipped templates, one file at a time.

## Every tool is a self-describing script

```bash
#!/usr/bin/env bash
# @name: git-sweep
# @type: tool
# @description: Delete local branches already merged into the base branch
# @usage: git-sweep [--base BRANCH] [--dry-run]
# @when: cleaning up stale local git branches after merges
# @tags: git,cleanup
# @requires:
# @arg: --dry-run  List branches that would be deleted, delete nothing
...
main() { ... }
```

These header lines are the single source of truth. They drive `tk list`, `tk info`,
the script's own `--help`, and the generated SKILL.md. `@description` and `@when`
become the text an agent reads to decide whether to use the tool, so write them
for that reader.

## Building tools

```bash
tk new json-pretty -d "Pretty-print JSON from stdin or a file" \
  -w "JSON output is hard to read" -t json -c 'python3 -m json.tool'
tk new deploy-check -e                    # scaffold with a TODO body, open in $EDITOR

tk new last-cmd -c "$(fc -ln -1)"         # capture the command you just ran

tk alias add gl 'git log --oneline -20'   # one alias → tool
alias | tk alias import - -t shell        # every alias in your current shell
tk alias import ~/.bash_aliases --dry-run # preview a file import
tk adopt ~/bin/backup.sh -d "Back up ~/docs to the NAS" -t backup

tk workflow release lint "test --fast" build "git-sync" \
  -d "Lint, test, build, sync" -w "cutting a release"
tk run release --dry-run                  # show the steps
tk run release --from 3                   # resume at step 3
```

How alias conversion works: the alias body becomes the script body, and `"$@"`
is appended, which matches how alias expansion passes arguments. Names that aren't
valid tool names are slugified (`g.` → `g`). Aliases that `cd` get a warning,
because a tool runs in its own process.

Use and maintain the library with `tk list [--tag git] [--type workflow] [--json]`,
`tk info <tool>`, `tk run <tool>`, `tk edit|cat|mv|rm <tool>`, `tk tag <tool> +new -old`,
`tk link` (symlinks every tool into `~/.local/bin`), and `tk doctor` (checks syntax,
metadata, missing dependencies, broken skill members, and runs shellcheck if installed).

## Turning tools into skills

```bash
tk skill new git-hygiene tag:git -d "Keep git repos tidy... Use when the user asks to clean up branches."
tk skill add git-hygiene port-who          # add specific tools
tk skill add git-hygiene --pick            # interactive picker (fzf, or a numbered menu)
tk skill remove git-hygiene port-who
tk skill show git-hygiene                  # members → resolved tools (tags + dependencies)
tk skill edit git-hygiene notes            # hand-written guidance kept across rebuilds
tk skill build git-hygiene --zip           # dist/skills/git-hygiene/ + git-hygiene.zip
tk skill install git-hygiene               # → ~/.claude/skills/git-hygiene (Claude Code)
tk skill build --all

tk skill from json-pretty                  # one tool → one skill, built
tk skill from tag:shell --name my-shortcuts --zip   # converted aliases → a skill
```

How members are resolved at build time:
- A `tag:<tag>` entry stays live: tools you tag later are picked up on the next build.
- Workflows pull in every tool they `@require`, so the bundled `scripts/` folder is complete.
- Workflows find sibling tools through `TOOLS_DIR`, which resolves to the script's own
  folder. The same file therefore runs from your library, from a `tk link` symlink, or
  from inside a built skill.

The generated SKILL.md has YAML frontmatter (`name`, `description`), an overview, a
tool index table, and a usage section per tool (command, options from `@arg`, and
workflow steps). Your `notes.md` is appended at the end. If a skill has no
description, one is generated from its members' `@description` and `@when` lines.
Skill names follow the Agent Skills rules: lowercase letters, digits and single
hyphens, at most 64 characters, and no `claude` or `anthropic`. Descriptions are
capped at 1024 characters.

To upload a skill to claude.ai, use the `.zip` from `--zip`. For Claude Code, use
`tk skill install` (set `TK_SKILLS_DEST` or pass `--dest .claude/skills` for a project-level install).

## Growing tk itself

```bash
tk extend stats        # creates commands/stats.sh with cmd_stats(); now `tk stats` works
```

Custom commands have access to every helper in `lib/core.sh` (`tool_names`, `meta`,
`set_meta`, `has_tag`, `pick_tools`, `render`, `info/ok/warn/die`, …). To change what
every new tool looks like (logging, a standard `--verbose` flag, a license header),
edit `templates/tool.sh.tmpl`.

## A suggested daily loop

1. You notice you typed something twice → `tk new x -c "$(fc -ln -1)"` or `tk alias add`.
2. Fill in `@description` and `@when` when you have a minute; `tk doctor` lists what's missing.
3. Tag as you go (`tk tag x +git`).
4. When a group has formed, run `tk skill new <area> tag:<tag>`, then `tk skill install <area>`.
5. Commit. `dist/` is regenerated on every build, so it's git-ignored.
