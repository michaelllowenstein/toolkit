# shellcheck shell=bash
# Tool lifecycle: init new workflow adopt alias list info run edit rm tag link

cmd_init() {
  local examples=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --examples) examples=1; shift ;;
      -h|--help) echo "usage: tk init [--examples]   create the library dirs in \$TK_HOME"; return 0 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  ensure_home
  mkdir -p "$TK_HOME/commands"
  [ -f "$TK_HOME/.gitignore" ] || printf 'dist/\n' >"$TK_HOME/.gitignore"
  if [ "$examples" = 1 ]; then
    local f n
    for f in "$TK_ROOT"/examples/tools/*.sh; do
      n="$(basename "$f")"
      if [ -e "$TK_TOOLS/$n" ]; then warn "exists, skipped: tools/$n"; else cp "$f" "$TK_TOOLS/$n"; chmod +x "$TK_TOOLS/$n"; fi
    done
    for f in "$TK_ROOT"/examples/skills/*; do
      n="$(basename "$f")"
      [ -e "$TK_SKILLS/$n" ] || cp -R "$f" "$TK_SKILLS/$n"
    done
    ok "examples installed (tk list; tk skill list)"
  fi
  ok "library ready at $TK_HOME"
}

# _create_tool <name> <type> <desc> <tags> <when> <usage> <requires> <body> <force>
_create_tool() {
  local name="$1" type="$2" desc="$3" tags="$4" when="$5" usage="$6" requires="$7" body="$8" force="${9:-0}"
  valid_name "$name" || die "invalid name '$name' (lowercase letters, digits, single hyphens; 1-64 chars)"
  ensure_home
  local f tmpl
  f="$(tool_path "$name")"
  if [ -e "$f" ] && [ "$force" != 1 ]; then die "tool '$name' already exists (use --force to overwrite)"; fi
  tmpl="$(tk_template "$type.sh.tmpl")"
  [ -f "$tmpl" ] || die "missing template: $tmpl"
  render "$tmpl" NAME "$name" DESC "$desc" TAGS "$(norm_tags "$tags")" WHEN "$when" \
    USAGE "$usage" REQUIRES "$requires" BODY "$body" >"$f"
  chmod +x "$f"
  ok "created $type '$name' → ${f#"$TK_HOME"/}"
}

cmd_new() {
  local name="" desc="" tags="" when="" cmd="" usage="" type=tool force=0 edit=0 s first req=""
  local -a steps=()
  while [ $# -gt 0 ]; do
    case "$1" in
      -d|--desc) need_val $# "$1"; desc="$2"; shift 2 ;;
      -t|--tags) need_val $# "$1"; tags="$2"; shift 2 ;;
      -w|--when) need_val $# "$1"; when="$2"; shift 2 ;;
      -c|--cmd)  need_val $# "$1"; cmd="$2"; shift 2 ;;
      -u|--usage) need_val $# "$1"; usage="$2"; shift 2 ;;
      -f|--force) force=1; shift ;;
      -e|--edit) edit=1; shift ;;
      --workflow) type=workflow; shift ;;
      -h|--help) _help_new; return 0 ;;
      -*) die "unknown option: $1" ;;
      *) if [ -z "$name" ]; then name="$1"; else steps+=("$1"); fi; shift ;;
    esac
  done
  [ -n "$name" ] || { _help_new; exit 1; }
  local body
  if [ "$type" = workflow ]; then
    [ ${#steps[@]} -gt 0 ] || warn "no steps given; add 'step <tool>' lines with: tk edit $name"
    body=""
    for s in ${steps[@]+"${steps[@]}"}; do
      first="${s%% *}"
      if tool_exists "$first"; then
        case " $req " in *" $first "*) ;; *) req="${req:+$req }$first" ;; esac
      else
        warn "step '$first' is not a library tool; it will run from PATH"
      fi
      body="${body}  step $s"$'\n'
    done
    [ -n "$body" ] || body="  # step some-tool --flag"$'\n'
    body="${body%$'\n'}"
    : "${usage:=[--dry-run] [--from N] [args...]}"
    : "${desc:=Workflow: ${steps[*]+${steps[*]}}}"
  else
    if [ -n "$cmd" ]; then
      body="  $cmd \"\$@\""
      : "${desc:=Run: $cmd}"
      : "${usage:=[args...]}"
    else
      body="  # TODO: implement $name. \"\$@\" holds the arguments.
  echo \"$name: not implemented yet (args: \$*)\" >&2
  return 1"
      : "${usage:=[options] [args...]}"
    fi
    : "${desc:=TODO: describe what $name does}"
  fi
  _create_tool "$name" "$type" "$desc" "$tags" "$when" "$usage" "$req" "$body" "$force"
  if [ "$edit" = 1 ]; then cmd_edit "$name"; fi
}
_help_new() {
  cat <<'EOF'
usage: tk new <name> [options]                     scaffold a tool from templates/tool.sh.tmpl
       tk new <name> --workflow <step>...          scaffold a workflow (same as: tk workflow)
  -d, --desc TEXT    one-line description (becomes SKILL.md text)
  -w, --when TEXT    when an agent/you should use it ("Use when ...")
  -t, --tags a,b     tags for grouping (tk list --tag, skill members tag:<t>)
  -c, --cmd CMD      body is CMD "$@"  (capture a one-liner: -c "$(fc -ln -1)")
  -u, --usage TEXT   argument synopsis
  -e, --edit         open in $EDITOR afterwards
  -f, --force        overwrite an existing tool
EOF
}

cmd_workflow() {
  if [ "${1:-}" = new ]; then shift; fi
  case "${1:-}" in ""|-h|--help)
    echo "usage: tk workflow [new] <name> <step> [<step> ...] [-d desc] [-t tags] [-w when]"
    echo "  each <step> is a tool name, optionally with args in quotes: \"git-sweep --dry-run\""
    return 0 ;;
  esac
  cmd_new --workflow "$@"
}

# Wrap an existing shell script into the library (adds the metadata header).
cmd_adopt() {
  local src="" name="" desc="" tags="" when="" force=0 move=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -d|--desc) need_val $# "$1"; desc="$2"; shift 2 ;;
      -t|--tags) need_val $# "$1"; tags="$2"; shift 2 ;;
      -w|--when) need_val $# "$1"; when="$2"; shift 2 ;;
      -f|--force) force=1; shift ;;
      --move) move=1; shift ;;
      -h|--help) echo "usage: tk adopt <script> [name] [-d desc] [-t tags] [-w when] [--move] [--force]"; return 0 ;;
      -*) die "unknown option: $1" ;;
      *) if [ -z "$src" ]; then src="$1"; else name="$1"; fi; shift ;;
    esac
  done
  [ -f "$src" ] || die "no such file: ${src:-<missing>}"
  [ -n "$name" ] || name="$(slugify "$(basename "$src" | sed -E 's/\.[^.]+$//')")"
  valid_name "$name" || die "invalid name '$name'"
  ensure_home
  local dst; dst="$(tool_path "$name")"
  if [ -e "$dst" ] && [ "$force" != 1 ]; then die "tool '$name' exists (use --force)"; fi
  local tmp; tmp="$(mktemp)"
  if grep -q '^# @name:' "$src"; then
    cp "$src" "$tmp"; set_meta "$tmp" name "$name"
  else
    : "${desc:=TODO: describe $name (adopted from $(basename "$src"))}"
    {
      if head -n1 "$src" | grep -q '^#!'; then head -n1 "$src"; else echo '#!/usr/bin/env bash'; fi
      printf '# @name: %s\n# @type: tool\n# @description: %s\n# @usage: %s [args...]\n# @when: %s\n# @tags: %s\n# @requires:\n# @version: 0.1.0\n' \
        "$name" "$desc" "$name" "$when" "$(norm_tags "$tags")"
      if head -n1 "$src" | grep -q '^#!'; then tail -n +2 "$src"; else cat "$src"; fi
    } >"$tmp"
  fi
  [ -n "$desc" ] && set_meta "$tmp" description "$desc"
  [ -n "$tags" ] && set_meta "$tmp" tags "$(norm_tags "$tags")"
  [ -n "$when" ] && set_meta "$tmp" when "$when"
  cp "$tmp" "$dst"; rm -f "$tmp"; chmod +x "$dst"
  if [ "$move" = 1 ]; then rm -f "$src"; fi
  ok "adopted $(basename "$src") as '$name' → ${dst#"$TK_HOME"/}"
}

# ---------------------------------------------------------------- aliases
cmd_alias() {
  local sub="${1:-help}"; [ $# -gt 0 ] && shift
  case "$sub" in
    add) _alias_add "$@" ;;
    import) _alias_import "$@" ;;
    *) cat <<'EOF'
usage: tk alias add <name> '<command>' [-d desc] [-t tags] [-w when] [--force]
       tk alias import [file|-] [-t tags] [--prefix p] [--only a,b] [--dry-run] [--force]
  Converts shell aliases into standalone tools: alias body + "$@".
  Import from your live shell with:   alias | tk alias import -
  or from a file:                     tk alias import ~/.bash_aliases
EOF
    ;;
  esac
}

_alias_add() {
  local name="" cmd="" desc="" tags="alias" when="" force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -d|--desc) need_val $# "$1"; desc="$2"; shift 2 ;;
      -t|--tags) need_val $# "$1"; tags="$2"; shift 2 ;;
      -w|--when) need_val $# "$1"; when="$2"; shift 2 ;;
      -f|--force) force=1; shift ;;
      -*) die "unknown option: $1" ;;
      *) if [ -z "$name" ]; then name="$1"; elif [ -z "$cmd" ]; then cmd="$1"; else cmd="$cmd $1"; fi; shift ;;
    esac
  done
  [ -n "$name" ] && [ -n "$cmd" ] || die "usage: tk alias add <name> '<command>'"
  case "$cmd" in "cd "*|cd) warn "'$name' runs cd: inside a tool this only affects the tool's own process" ;; esac
  _create_tool "$name" tool "${desc:-Shortcut for: $cmd}" "$tags" "${when:-Use instead of typing: $cmd}" \
    "[args...]" "" "  $cmd \"\$@\"" "$force"
}

# Parse one alias definition line. Sets A_NAME and A_VAL; returns 1 if not an alias.
_parse_alias_line() {
  local l; l="$(trim "$1")"
  case "$l" in alias\ *) l="$(trim "${l#alias }")" ;; *) return 1 ;; esac
  while :; do case "$l" in -*) l="$(trim "${l#* }")" ;; *) break ;; esac; done   # alias -g / alias --
  case "$l" in *=*) ;; *) return 1 ;; esac
  A_NAME="${l%%=*}"
  local v="${l#*=}"
  case "$v" in
    \'*)
      v="${v#\'}"; v="${v%\'*}"      # drop the closing quote and anything after it
      v="$(printf '%s' "$v" | sed "s/'\\\\''/'/g")" ;;
    \"*)
      v="${v#\"}"; v="${v%\"*}"
      v="$(printf '%s' "$v" | sed 's/\\"/"/g')" ;;
    *) v="${v%%[[:space:]]#*}" ;;
  esac
  A_VAL="$v"
  [ -n "$A_NAME" ] && [ -n "$A_VAL" ]
}

_alias_import() {
  local src="-" tags="alias" prefix="" only="" dry=0 force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -t|--tags) need_val $# "$1"; tags="$2"; shift 2 ;;
      --prefix) need_val $# "$1"; prefix="$2"; shift 2 ;;
      --only) need_val $# "$1"; only=",$2,"; shift 2 ;;
      -n|--dry-run) dry=1; shift ;;
      -f|--force) force=1; shift ;;
      -) src="-"; shift ;;
      -*) die "unknown option: $1" ;;
      *) src="$1"; shift ;;
    esac
  done
  local input
  if [ "$src" = - ]; then
    [ ! -t 0 ] || die "nothing on stdin. Try: alias | tk alias import -   (or pass a file)"
    input="$(cat)"
  else
    [ -f "$src" ] || die "no such file: $src"; input="$(cat "$src")"
  fi
  local line tn made=0 skip=0
  while IFS= read -r line; do
    A_NAME=""; A_VAL=""
    _parse_alias_line "$line" || continue
    if [ -n "$only" ]; then case "$only" in *",$A_NAME,"*) ;; *) continue ;; esac; fi
    tn="$(slugify "$prefix$A_NAME")"
    if ! valid_name "$tn"; then warn "skip '$A_NAME': can't make a valid tool name"; skip=$((skip+1)); continue; fi
    [ "$tn" = "$prefix$A_NAME" ] || info "'$A_NAME' → tool name '$tn'"
    if tool_exists "$tn" && [ "$force" != 1 ]; then warn "skip '$tn': already exists (--force to overwrite)"; skip=$((skip+1)); continue; fi
    if [ "$dry" = 1 ]; then printf '  %-20s ← %s\n' "$tn" "$A_VAL"; made=$((made+1)); continue; fi
    _alias_add "$tn" "$A_VAL" -t "$tags" --force
    made=$((made+1))
  done <<<"$input"
  if [ "$dry" = 1 ]; then info "dry run: $made would be created, $skip skipped"
  else ok "imported $made alias(es), skipped $skip"; fi
}

# ---------------------------------------------------------------- browse
cmd_list() {
  local tag="" json=0 names=0 type="" t f first=1
  while [ $# -gt 0 ]; do
    case "$1" in
      -t|--tag) need_val $# "$1"; tag="$2"; shift 2 ;;
      --type) need_val $# "$1"; type="$2"; shift 2 ;;
      --json) json=1; shift ;;
      --names) names=1; shift ;;
      -h|--help) echo "usage: tk list [--tag t] [--type tool|workflow] [--names|--json]"; return 0 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  [ "$json" = 1 ] && printf '['
  for t in $(tool_names); do
    f="$(tool_path "$t")"
    if [ -n "$tag" ] && ! has_tag "$t" "$tag"; then continue; fi
    if [ -n "$type" ] && [ "$(meta "$f" type)" != "$type" ]; then continue; fi
    if [ "$names" = 1 ]; then printf '%s\n' "$t"
    elif [ "$json" = 1 ]; then
      [ "$first" = 1 ] || printf ','; first=0
      printf '{"name":"%s","type":"%s","description":"%s","when":"%s","tags":"%s","requires":"%s"}' \
        "$t" "$(json_esc "$(meta "$f" type)")" "$(json_esc "$(meta "$f" description)")" \
        "$(json_esc "$(meta "$f" when)")" "$(json_esc "$(norm_tags "$(meta "$f" tags)")")" "$(json_esc "$(meta "$f" requires)")"
    else
      printf '%-22s %-9s %-18s %s\n' "$t" "$(meta "$f" type)" "$(norm_tags "$(meta "$f" tags)")" "$(meta "$f" description)"
    fi
  done
  if [ "$json" = 1 ]; then printf ']\n'; fi
}

cmd_info() {
  [ -n "${1:-}" ] || die "usage: tk info <tool>"
  require_tool "$1"
  local t="$1" f k v s
  f="$(tool_path "$t")"
  printf '%s  %s\n' "$t" "$(dim "${f#"$TK_HOME"/}")"
  for k in type description usage when tags requires version; do
    v="$(meta "$f" "$k")"
    [ -n "$v" ] && printf '  %-12s %s\n' "$k" "$v"
  done
  meta_all "$f" arg | sed 's/^/  arg          /'
  local in=""
  for s in $(_skill_names); do
    if _skill_resolve "$s" 2>/dev/null | grep -qx "$t"; then in="${in:+$in, }$s"; fi
  done
  printf '  %-12s %s\n' skills "${in:-(none)}"
}

cmd_run() {
  [ -n "${1:-}" ] || die "usage: tk run <tool> [args...]"
  require_tool "$1"
  local f; f="$(tool_path "$1")"; shift
  TK_TOOLS_DIR="$TK_TOOLS" exec bash "$f" "$@"
}

cmd_edit() {
  [ -n "${1:-}" ] || die "usage: tk edit <tool>"
  require_tool "$1"
  "${VISUAL:-${EDITOR:-vi}}" "$(tool_path "$1")"
}

cmd_cat() { [ -n "${1:-}" ] || die "usage: tk cat <tool>"; require_tool "$1"; cat "$(tool_path "$1")"; }

cmd_rm() {
  local yes=0 t
  local -a ts=()
  while [ $# -gt 0 ]; do case "$1" in -y|--yes) yes=1; shift ;; *) ts+=("$1"); shift ;; esac; done
  [ ${#ts[@]} -gt 0 ] || die "usage: tk rm <tool>... [-y]"
  for t in "${ts[@]}"; do
    require_tool "$t"
    if [ "$yes" = 1 ] || confirm "delete tool '$t'?"; then
      rm -f "$(tool_path "$t")"; ok "removed $t"
      { grep -lx "$t" "$TK_SKILLS"/*/members 2>/dev/null || true; } | while read -r m; do
        warn "still listed in skill '$(basename "$(dirname "$m")")' (tk skill remove $(basename "$(dirname "$m")") $t)"
      done
    fi
  done
}

cmd_mv() {
  [ $# -eq 2 ] || die "usage: tk mv <old> <new>"
  require_tool "$1"; valid_name "$2" || die "invalid name '$2'"
  tool_exists "$2" && die "tool '$2' exists"
  mv "$(tool_path "$1")" "$(tool_path "$2")"
  set_meta "$(tool_path "$2")" name "$2"
  sed -i.bak -E "s/^# @usage: $1( |$)/# @usage: $2\1/" "$(tool_path "$2")" && rm -f "$(tool_path "$2").bak"
  local m
  for m in "$TK_SKILLS"/*/members; do
    [ -e "$m" ] || continue
    if grep -qx "$1" "$m"; then sed -i.bak "s/^$1\$/$2/" "$m" && rm -f "$m.bak"; fi
  done
  ok "renamed $1 → $2 (skill memberships updated; check workflows that call '$1')"
}

cmd_tag() {
  [ -n "${1:-}" ] || die "usage: tk tag <tool> +add -remove ...   (no changes: show tags)"
  require_tool "$1"
  local t="$1" f cur x out; shift
  f="$(tool_path "$t")"; cur=" $(tool_tags "$t") "
  [ $# -gt 0 ] || { printf '%s\n' "$(trim "$cur")"; return 0; }
  for x in "$@"; do
    case "$x" in
      +*) x="${x#+}"; case "$cur" in *" $x "*) ;; *) cur="$cur$x " ;; esac ;;
      -*) x="${x#-}"; cur="${cur// $x / }" ;;
      *) case "$cur" in *" $x "*) ;; *) cur="$cur$x " ;; esac ;;
    esac
  done
  out="$(norm_tags "$cur")"
  set_meta "$f" tags "$out"
  ok "$t tags: ${out:-(none)}"
}

cmd_link() {
  local dest="${TK_BIN:-$HOME/.local/bin}" prefix="" unlink=0 t n
  while [ $# -gt 0 ]; do
    case "$1" in
      --dest) need_val $# "$1"; dest="$2"; shift 2 ;;
      --prefix) need_val $# "$1"; prefix="$2"; shift 2 ;;
      --unlink) unlink=1; shift ;;
      -h|--help) echo "usage: tk link [--dest DIR] [--prefix p] [--unlink]   symlink every tool onto your PATH"; return 0 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  mkdir -p "$dest"; n=0
  for t in $(tool_names); do
    if [ "$unlink" = 1 ]; then
      [ -L "$dest/$prefix$t" ] && rm -f "$dest/$prefix$t" && n=$((n+1))
    else
      if [ -e "$dest/$prefix$t" ] && [ ! -L "$dest/$prefix$t" ]; then warn "skip $prefix$t: a real file exists in $dest"; continue; fi
      ln -sf "$(tool_path "$t")" "$dest/$prefix$t"; n=$((n+1))
    fi
  done
  if [ "$unlink" = 1 ]; then ok "unlinked $n tool(s) from $dest"; else ok "linked $n tool(s) into $dest"; fi
  case ":$PATH:" in *":$dest:"*) ;; *) warn "$dest is not on your PATH" ;; esac
}
