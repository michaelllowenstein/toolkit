# shellcheck shell=bash
# Meta commands: help version home doctor completion extend

cmd_version() { printf 'tk %s\n' "$TK_VERSION"; }
cmd_home() { printf '%s\n' "$TK_HOME"; }

cmd_help() {
  cat <<EOF
tk $TK_VERSION — grow a library of CLI tools & workflows, compile groups into LLM skills
library: $TK_HOME

BUILD TOOLS
  new <name> [-d desc] [-w when] [-t tags] [-c cmd]   scaffold a tool from a template
  workflow <name> <step>...                           chain tools into a workflow
  alias add <name> '<cmd>'                            turn one alias into a tool
  alias import [file|-]                               bulk-convert aliases (alias | tk alias import -)
  adopt <script> [name]                               bring an existing script into the library
  edit|cat|rm|mv <tool>                               maintain tools
  tag <tool> +a -b                                    add/remove tags

USE TOOLS
  list [--tag t] [--type workflow] [--json]           browse the library
  info <tool>                                         metadata + skill membership
  run <tool> [args]                                   run a tool
  link [--dest ~/.local/bin] [--prefix p]             put every tool on your PATH

SKILLS (groups of tools → SKILL.md + scripts/)
  skill new <skill> [tool|tag:t ...] [--pick]         define a parent skill
  skill add|remove <skill> <tool|tag:t>... [--pick]   manage members
  skill list | show <skill> | set <skill> description "..."
  skill build <skill>|--all [--zip]                   compile to dist/skills/<skill>/
  skill install <skill> [--dest ~/.claude/skills]     build + install
  skill from <tool|tag:t>... --name <skill> [--zip]   one-shot conversion

META
  init [--examples]   doctor   completion   extend <cmd>   home   version
Run 'tk <command> --help' for details.
EOF
}

cmd_doctor() {
  local errs=0 warns=0 t f n r s m e
  for t in $(tool_names); do
    f="$(tool_path "$t")"
    if ! bash -n "$f" 2>/dev/null; then printf '%s\n' "${C_R}✗${C_0} $t: syntax error (bash -n $f)"; errs=$((errs+1)); fi
    n="$(meta "$f" name)"
    if [ "$n" != "$t" ]; then printf '%s\n' "${C_R}✗${C_0} $t: @name is '$n' (expected '$t')"; errs=$((errs+1)); fi
    case "$(meta "$f" description)" in
      ""|TODO*) printf '%s\n' "${C_Y}!${C_0} $t: needs a real @description"; warns=$((warns+1)) ;;
    esac
    if [ -z "$(meta "$f" when)" ]; then printf '%s\n' "${C_Y}!${C_0} $t: no @when (helps agents decide when to use it)"; warns=$((warns+1)); fi
    for r in $(meta "$f" requires | tr ',' ' '); do
      tool_exists "$r" || { printf '%s\n' "${C_R}✗${C_0} $t: @requires missing tool '$r'"; errs=$((errs+1)); }
    done
    [ -x "$f" ] || { printf '%s\n' "${C_Y}!${C_0} $t: not executable (chmod +x)"; warns=$((warns+1)); }
    if command -v shellcheck >/dev/null 2>&1 && ! shellcheck -S warning "$f" >/dev/null 2>&1; then
      printf '%s\n' "${C_Y}!${C_0} $t: shellcheck warnings (shellcheck $f)"; warns=$((warns+1))
    fi
  done
  for s in $(_skill_names); do
    _valid_skill_name "$s" || { printf '%s\n' "${C_R}✗${C_0} skill $s: invalid name"; errs=$((errs+1)); }
    while IFS= read -r m || [ -n "$m" ]; do
      e="$(trim "${m%%#*}")"; [ -n "$e" ] || continue
      case "$e" in
        tag:*) [ -n "$(cmd_list --tag "${e#tag:}" --names)" ] || { printf '%s\n' "${C_Y}!${C_0} skill $s: '$e' matches no tools"; warns=$((warns+1)); } ;;
        *) tool_exists "$e" || { printf '%s\n' "${C_R}✗${C_0} skill $s: member '$e' does not exist"; errs=$((errs+1)); } ;;
      esac
    done <"$(_skill_dir "$s")/members"
  done
  printf '%s\n' "doctor: $(tool_names | grep -c . || true) tools, $(_skill_names | grep -c . || true) skills — $errs error(s), $warns warning(s)"
  [ "$errs" -eq 0 ]
}

cmd_extend() {
  local name="${1:-}"
  case "$name" in ""|-h|--help) echo "usage: tk extend <command>   scaffold \$TK_HOME/commands/<command>.sh → 'tk <command>'"; return 0 ;; esac
  valid_name "$name" || die "invalid command name '$name'"
  local fn="${name//-/_}" f="$TK_HOME/commands/$name.sh"
  declare -F "cmd_$fn" >/dev/null && die "'tk $name' already exists"
  mkdir -p "$TK_HOME/commands"
  render "$(tk_template command.sh.tmpl)" NAME "$name" FN "$fn" >"$f"
  ok "created ${f#"$TK_HOME"/} — try: tk $name"
}

cmd_completion() {
  cat <<'EOF'
# tk bash completion — add to ~/.bashrc:  eval "$(tk completion)"
_tk_complete() {
  local cur="${COMP_WORDS[COMP_CWORD]}" c1="${COMP_WORDS[1]:-}"
  if [ "$COMP_CWORD" -eq 1 ]; then
    COMPREPLY=($(compgen -W "init new workflow alias adopt list info run edit cat rm mv tag link skill doctor completion extend home version help" -- "$cur"))
    return
  fi
  case "$c1" in
    run|info|edit|cat|rm|mv|tag) COMPREPLY=($(compgen -W "$(tk list --names 2>/dev/null)" -- "$cur")) ;;
    alias) [ "$COMP_CWORD" -eq 2 ] && COMPREPLY=($(compgen -W "add import" -- "$cur")) ;;
    skill)
      if [ "$COMP_CWORD" -eq 2 ]; then
        COMPREPLY=($(compgen -W "new add remove list show set edit build install from delete help" -- "$cur"))
      else
        COMPREPLY=($(compgen -W "$(tk skill list --names 2>/dev/null) $(tk list --names 2>/dev/null)" -- "$cur"))
      fi ;;
  esac
}
complete -F _tk_complete tk
EOF
}
