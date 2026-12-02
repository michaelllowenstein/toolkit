# shellcheck shell=bash
# Skills: group tools into a parent SKILL and compile it to SKILL.md + scripts/.
#
# skills/<name>/skill.conf   name=, description=, overview=  (key=value, one per line)
# skills/<name>/members      one entry per line: a tool name, or tag:<tag> (dynamic)
# skills/<name>/notes.md     hand-written guidance appended to SKILL.md on build

_skill_names() {
  local d
  for d in "$TK_SKILLS"/*/; do
    [ -f "${d}skill.conf" ] || continue
    basename "$d"
  done
}
_skill_dir() { printf '%s/%s' "$TK_SKILLS" "$1"; }
_require_skill() { [ -f "$(_skill_dir "$1")/skill.conf" ] || die "no such skill: $1 (see: tk skill list)"; }

conf_get() { # conf_get <file> <key>
  awk -v k="$2" 'index($0, k "=")==1 { print substr($0, length(k)+2); exit }' "$1"
}
conf_set() { # conf_set <file> <key> <value>
  local tmp; tmp="$(mktemp)"
  awk -v k="$2" -v v="$3" 'index($0, k "=")==1 { if (!d) print k "=" v; d=1; next } { print } END { if (!d) print k "=" v }' "$1" >"$tmp"
  cat "$tmp" >"$1"; rm -f "$tmp"
}

_valid_skill_name() {
  valid_name "$1" || return 1
  case "$1" in *claude*|*anthropic*) return 1 ;; esac   # reserved words in Agent Skills names
}

# _skill_resolve <skill> -> tools in order: explicit members, tag: expansions,
# then dependencies (@requires) transitively. Deduplicated.
_skill_resolve() {
  local s="$1" m entry t d seen=" " i=0
  local -a queue=() out=()
  m="$(_skill_dir "$s")/members"
  [ -f "$m" ] || return 0
  while IFS= read -r entry || [ -n "$entry" ]; do
    entry="$(trim "${entry%%#*}")"
    [ -n "$entry" ] || continue
    case "$entry" in
      tag:*) for t in $(tool_names); do if has_tag "$t" "${entry#tag:}"; then queue+=("$t"); fi; done ;;
      *) queue+=("$entry") ;;
    esac
  done <"$m"
  while [ "$i" -lt "${#queue[@]}" ]; do
    t="${queue[$i]}"; i=$((i + 1))
    case "$seen" in *" $t "*) continue ;; esac
    if ! tool_exists "$t"; then warn "skill '$s': member '$t' does not exist"; continue; fi
    seen="$seen$t "; out+=("$t")
    for d in $(meta "$(tool_path "$t")" requires | tr ',' ' '); do queue+=("$d"); done
  done
  if [ ${#out[@]} -gt 0 ]; then printf '%s\n' "${out[@]}"; fi
}

cmd_skill() {
  local sub="${1:-list}"; [ $# -gt 0 ] && shift
  case "$sub" in
    new|create) _skill_new "$@" ;;
    add)        _skill_add "$@" ;;
    remove)     _skill_remove "$@" ;;
    list|ls)    _skill_list "$@" ;;
    show)       _skill_show "$@" ;;
    edit)       _skill_edit "$@" ;;
    set)        _skill_set "$@" ;;
    build)      _skill_build "$@" ;;
    install)    _skill_install "$@" ;;
    from)       _skill_from "$@" ;;
    delete)     _skill_delete "$@" ;;
    -h|--help|help) _skill_help ;;
    *) die "unknown skill command '$sub' (try: tk skill help)" ;;
  esac
}

_skill_help() {
  cat <<'EOF'
usage: tk skill <command>
  new <skill> [member...] [-d desc] [--pick] [--force]   create a skill (members optional)
  add <skill> <tool|tag:t>... | --pick                   add members (--pick = interactive)
  remove <skill> <member>...                             remove members
  list [--names]                                         list skills
  show <skill>                                           config, members, resolved tools
  set <skill> description|overview "<text>"              set a field
  edit <skill> [conf|members|notes]                      open a file in $EDITOR
  build <skill>|--all [--zip] [--out DIR]                compile to DIR/<skill>/SKILL.md + scripts/
  install <skill> [--dest DIR] [--no-build]              copy build into DIR (~/.claude/skills)
  from <tool|tag:t>... --name <skill> [-d desc] [--zip]  one shot: new + build
  delete <skill> [-y]                                    delete a skill definition
Members can be tool names or tag:<tag> (re-resolved on every build). Tools that a
member @requires (e.g. workflow steps) are bundled automatically.
EOF
}

_skill_new() {
  local s="" desc="" pick=0 force=0
  local -a members=()
  while [ $# -gt 0 ]; do
    case "$1" in
      -d|--desc) need_val $# "$1"; desc="$2"; shift 2 ;;
      --pick) pick=1; shift ;;
      -f|--force) force=1; shift ;;
      -*) die "unknown option: $1" ;;
      *) if [ -z "$s" ]; then s="$1"; else members+=("$1"); fi; shift ;;
    esac
  done
  [ -n "$s" ] || die "usage: tk skill new <skill> [member...] [-d desc] [--pick]"
  _valid_skill_name "$s" || die "invalid skill name '$s' (lowercase, digits, single hyphens, ≤64; must not contain 'claude' or 'anthropic')"
  ensure_home
  local dir; dir="$(_skill_dir "$s")"
  if [ -f "$dir/skill.conf" ] && [ "$force" != 1 ]; then die "skill '$s' exists (use: tk skill add $s …)"; fi
  mkdir -p "$dir"
  printf '# tk skill config — description is what makes an agent pick this skill:\n# say WHAT it does and WHEN to use it. Leave empty to auto-generate.\nname=%s\ndescription=%s\noverview=\n' \
    "$s" "$desc" >"$dir/skill.conf"
  printf '# members of skill %s: tool names or tag:<tag>, one per line\n' "$s" >"$dir/members"
  [ -f "$dir/notes.md" ] || render "$(tk_template notes.md.tmpl)" NAME "$s" >"$dir/notes.md"
  ok "created skill '$s' → ${dir#"$TK_HOME"/}/"
  if [ ${#members[@]} -gt 0 ] || [ "$pick" = 1 ]; then
    local -a a=("$s"); [ "$pick" = 1 ] && a+=(--pick)
    _skill_add "${a[@]}" ${members[@]+"${members[@]}"}
  fi
}

_skill_add() {
  local s="${1:-}" x pick=0
  [ -n "$s" ] || die "usage: tk skill add <skill> <tool|tag:t>... | --pick"
  shift; _require_skill "$s"
  local -a items=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --pick) pick=1; shift ;;
      -t|--tag) need_val $# "$1"; items+=("tag:$2"); shift 2 ;;
      *) items+=("$1"); shift ;;
    esac
  done
  if [ "$pick" = 1 ]; then
    while IFS= read -r x; do [ -n "$x" ] && items+=("$x"); done <<<"$(pick_tools)"
  fi
  [ ${#items[@]} -gt 0 ] || die "nothing to add"
  local m n=0; m="$(_skill_dir "$s")/members"
  for x in "${items[@]}"; do
    case "$x" in
      tag:*) ;;
      *) tool_exists "$x" || { warn "skip '$x': no such tool"; continue; } ;;
    esac
    if grep -qxF "$x" "$m"; then info "'$x' already in $s"; continue; fi
    printf '%s\n' "$x" >>"$m"; n=$((n + 1))
  done
  ok "added $n member(s) to $s ($(_skill_resolve "$s" | grep -c . || true) tool(s) resolved)"
}

_skill_remove() {
  local s="${1:-}" x tmp
  [ -n "$s" ] && [ $# -ge 2 ] || die "usage: tk skill remove <skill> <member>..."
  shift; _require_skill "$s"
  local m; m="$(_skill_dir "$s")/members"
  for x in "$@"; do
    if grep -qxF "$x" "$m"; then
      tmp="$(mktemp)"; grep -vxF "$x" "$m" >"$tmp" || true; cat "$tmp" >"$m"; rm -f "$tmp"
      ok "removed '$x' from $s"
    else
      warn "'$x' is not a direct member of $s (it may come from a tag: entry or a dependency)"
    fi
  done
}

_skill_list() {
  local s n c
  if [ "${1:-}" = --names ]; then _skill_names; return 0; fi
  for s in $(_skill_names); do
    n="$(_skill_resolve "$s" 2>/dev/null | grep -c . || true)"
    c="$(conf_get "$(_skill_dir "$s")/skill.conf" description)"
    printf '%-24s %3s tools  %s\n' "$s" "$n" "${c:-$(dim '(auto description)')}"
  done
}

_skill_show() {
  [ -n "${1:-}" ] || die "usage: tk skill show <skill>"
  _require_skill "$1"
  local s="$1" d t direct
  d="$(_skill_dir "$s")"
  printf '%s  %s\n' "$s" "$(dim "${d#"$TK_HOME"/}/")"
  printf '  description  %s\n' "$(_skill_description "$s")"
  printf '  members      %s\n' "$(grep -vE '^[[:space:]]*(#|$)' "$d/members" | tr '\n' ' ')"
  printf '  resolves to:\n'
  direct=" $(grep -vE '^[[:space:]]*(#|$)' "$d/members" | tr '\n' ' ') "
  for t in $(_skill_resolve "$s"); do
    local why=""
    case "$direct" in *" $t "*) ;; *) why="$(dim '(via tag or dependency)')" ;; esac
    printf '    %-22s %s %s\n' "$t" "$(meta "$(tool_path "$t")" description)" "$why"
  done
  [ -d "$TK_DIST/skills/$s" ] && printf '  built        %s\n' "${TK_DIST#"$TK_HOME"/}/skills/$s/SKILL.md"
  return 0
}

_skill_set() {
  [ $# -ge 3 ] || die "usage: tk skill set <skill> description|overview \"<text>\""
  _require_skill "$1"
  case "$2" in description|overview) ;; *) die "field must be description or overview" ;; esac
  conf_set "$(_skill_dir "$1")/skill.conf" "$2" "$3"
  ok "$1: $2 updated"
}

_skill_edit() {
  [ -n "${1:-}" ] || die "usage: tk skill edit <skill> [conf|members|notes]"
  _require_skill "$1"
  local f
  case "${2:-members}" in conf) f=skill.conf ;; members) f=members ;; notes) f=notes.md ;; *) die "conf|members|notes" ;; esac
  "${VISUAL:-${EDITOR:-vi}}" "$(_skill_dir "$1")/$f"
}

_skill_delete() {
  [ -n "${1:-}" ] || die "usage: tk skill delete <skill> [-y]"
  _require_skill "$1"
  if [ "${2:-}" = -y ] || confirm "delete skill definition '$1'? (tools are kept)"; then
    rm -rf "$(_skill_dir "$1")"; ok "deleted skill $1"
  fi
}

# ---------------------------------------------------------------- build
_skill_description() {
  local s="$1" d t descs="" whens="" w
  d="$(conf_get "$(_skill_dir "$s")/skill.conf" description)"
  if [ -z "$d" ]; then
    for t in $(_skill_resolve "$s" 2>/dev/null); do
      descs="${descs:+$descs; }$t ($(meta "$(tool_path "$t")" description))"
      w="$(meta "$(tool_path "$t")" when)"
      [ -n "$w" ] && whens="${whens:+$whens; }$w"
    done
    d="CLI utilities: ${descs:-none}."
    [ -n "$whens" ] && d="$d Use when: $whens."
  fi
  printf '%s' "$d" | tr '\n' ' ' | cut -c1-1024
}

_md_cell() { printf '%s' "$1" | sed 's/|/\\|/g'; }

_tool_section() {
  local t="$1" f d w u ty args steps
  f="$(tool_path "$t")"
  d="$(meta "$f" description)"; w="$(meta "$f" when)"; u="$(meta "$f" usage)"; ty="$(meta "$f" type)"
  args="$(trim "${u#"$t"}")"
  printf '### `%s`\n\n%s\n\n' "$t" "$d"
  [ -n "$w" ] && printf '**Use when:** %s\n\n' "$w"
  printf '```bash\nbash scripts/%s.sh%s\n```\n' "$t" "${args:+ $args}"
  if grep -q '^# @arg:' "$f"; then
    printf '\nOptions:\n\n'
    meta_all "$f" arg | awk '{
      n = match($0, /  +/)
      if (n) { flag = substr($0, 1, n-1); text = substr($0, n + RLENGTH); printf "- `%s` — %s\n", flag, text }
      else printf "- `%s`\n", $0 }'
  fi
  if [ "$ty" = workflow ]; then
    steps="$(grep -E '^[[:space:]]+step ' "$f" | sed -E 's/^[[:space:]]+step[[:space:]]+//' | awk '{ printf "%d. `%s`\n", NR, $0 }')"
    [ -n "$steps" ] && printf '\nRuns these steps in order (each is a script in `scripts/` or a command on PATH):\n\n%s\n' "$steps"
  fi
}

_zip_dir() { # _zip_dir <parent> <name> <dest.zip>
  rm -f "$3"
  if command -v zip >/dev/null 2>&1; then (cd "$1" && zip -qr "$3" "$2")
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$1" "$2" "$3" <<'PY'
import os, sys, zipfile
parent, name, dest = sys.argv[1:4]
with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(os.path.join(parent, name)):
        for f in files:
            p = os.path.join(root, f)
            z.write(p, os.path.relpath(p, parent))
PY
  else
    warn "neither zip nor python3 found; writing a .tar.gz instead"
    tar -czf "${3%.zip}.tar.gz" -C "$1" "$2"
  fi
}

_skill_build_one() {
  local s="$1" outroot="$2" zip="$3"
  _require_skill "$s"
  local tools t f out desc ov title index="" sections="" notes="" count=0
  tools="$(_skill_resolve "$s")"
  [ -n "$tools" ] || die "skill '$s' has no (existing) members — add some: tk skill add $s <tool>"
  desc="$(_skill_description "$s")"
  [ ${#desc} -le 1024 ] || warn "description over 1024 chars was truncated"
  ov="$(conf_get "$(_skill_dir "$s")/skill.conf" overview)"
  title="$(printf '%s' "$s" | awk -F- '{ for (i=1;i<=NF;i++) $i = toupper(substr($i,1,1)) substr($i,2); print }')"
  : "${ov:=$desc}"

  out="$outroot/$s"
  [ -n "$s" ] && rm -rf "$out"
  mkdir -p "$out/scripts"
  for t in $tools; do
    f="$(tool_path "$t")"
    cp "$f" "$out/scripts/$t.sh"; chmod +x "$out/scripts/$t.sh"
    bash -n "$f" 2>/dev/null || warn "$t has a syntax error (bash -n)"
    case "$(meta "$f" description)" in TODO*|"") warn "$t has no real @description yet" ;; esac
    index="$index| \`$t\` | $(meta "$f" type) | $(_md_cell "$(meta "$f" description)") |"$'\n'
    sections="$sections$(_tool_section "$t")"$'\n\n'
    count=$((count + 1))
  done
  index="${index%$'\n'}"
  if [ -f "$(_skill_dir "$s")/notes.md" ]; then
    # strip <!-- ... --> comments, keep the rest
    notes="$(awk '/<!--/{c=1} !c{print} /-->/{c=0}' "$(_skill_dir "$s")/notes.md")"
  fi
  render "$(tk_template SKILL.md.tmpl)" NAME "$s" DESCRIPTION "$(printf '%s' "$desc" | sed 's/\\/\\\\/g; s/"/\\"/g')" \
    TITLE "$title" OVERVIEW "$ov" COUNT "$count" TOOL_INDEX "$index" TOOL_SECTIONS "$sections" NOTES "$notes" \
    | cat -s >"$out/SKILL.md"
  ok "built $s ($count tools) → ${out#"$TK_HOME"/}/SKILL.md"
  if [ "$zip" = 1 ]; then
    _zip_dir "$outroot" "$s" "$(cd "$outroot" && pwd)/$s.zip"
    ok "packaged → ${outroot#"$TK_HOME"/}/$s.zip"
  fi
}

_skill_build() {
  local all=0 zip=0 out="$TK_DIST/skills" s
  local -a names=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --all) all=1; shift ;;
      --zip) zip=1; shift ;;
      --out) need_val $# "$1"; out="$2"; shift 2 ;;
      -*) die "unknown option: $1" ;;
      *) names+=("$1"); shift ;;
    esac
  done
  if [ "$all" = 1 ]; then while IFS= read -r s; do [ -n "$s" ] && names+=("$s"); done <<<"$(_skill_names)"; fi
  [ ${#names[@]} -gt 0 ] || die "usage: tk skill build <skill>|--all [--zip] [--out DIR]"
  mkdir -p "$out"
  for s in "${names[@]}"; do _skill_build_one "$s" "$out" "$zip"; done
}

_skill_install() {
  local s="" dest="${TK_SKILLS_DEST:-$HOME/.claude/skills}" build=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --dest) need_val $# "$1"; dest="$2"; shift 2 ;;
      --no-build) build=0; shift ;;
      -*) die "unknown option: $1" ;;
      *) s="$1"; shift ;;
    esac
  done
  [ -n "$s" ] || die "usage: tk skill install <skill> [--dest DIR] [--no-build]"
  if [ "$build" = 1 ]; then _skill_build_one "$s" "$TK_DIST/skills" 0; fi
  [ -d "$TK_DIST/skills/$s" ] || die "not built yet: tk skill build $s"
  mkdir -p "$dest"; rm -rf "${dest:?}/$s"
  cp -R "$TK_DIST/skills/$s" "$dest/$s"
  ok "installed $s → $dest/$s"
}

_skill_from() {
  local name="" desc="" zip=0
  local -a items=()
  while [ $# -gt 0 ]; do
    case "$1" in
      -n|--name) need_val $# "$1"; name="$2"; shift 2 ;;
      -d|--desc) need_val $# "$1"; desc="$2"; shift 2 ;;
      --zip) zip=1; shift ;;
      -*) die "unknown option: $1" ;;
      *) items+=("$1"); shift ;;
    esac
  done
  [ ${#items[@]} -gt 0 ] || die "usage: tk skill from <tool|tag:t>... [--name skill] [-d desc] [--zip]"
  [ -n "$name" ] || { [ ${#items[@]} -eq 1 ] && name="$(slugify "${items[0]#tag:}")"; }
  [ -n "$name" ] || die "--name is required when converting several tools"
  if [ -f "$(_skill_dir "$name")/skill.conf" ]; then _skill_add "$name" "${items[@]}"
  else _skill_new "$name" -d "$desc" "${items[@]}"; fi
  local -a b=("$name"); [ "$zip" = 1 ] && b+=(--zip)
  _skill_build "${b[@]}"
}
