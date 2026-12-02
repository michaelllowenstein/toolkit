# shellcheck shell=bash
# Core helpers shared by every tk command. Bash 3.2+ compatible (macOS default).

TK_TOOLS="$TK_HOME/tools"
TK_SKILLS="$TK_HOME/skills"
TK_DIST="$TK_HOME/dist"
# Templates in TK_HOME override the shipped ones file-by-file.
tk_template() {
  if [ -f "$TK_HOME/templates/$1" ]; then printf '%s\n' "$TK_HOME/templates/$1"
  else printf '%s\n' "$TK_ROOT/templates/$1"; fi
}

# ---------------------------------------------------------------- output
if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_B=$'\033[34m'; C_D=$'\033[2m'; C_0=$'\033[0m'
else
  C_R=""; C_G=""; C_Y=""; C_B=""; C_D=""; C_0=""
fi
info() { printf '%s\n' "${C_B}::${C_0} $*" >&2; }
ok()   { printf '%s\n' "${C_G}✓${C_0} $*" >&2; }
warn() { printf '%s\n' "${C_Y}!${C_0} $*" >&2; }
die()  { printf '%s\n' "${C_R}✗${C_0} $*" >&2; exit 1; }
dim()  { printf '%s' "${C_D}$*${C_0}"; }

# need_val <argc> <flag>: die unless the flag has a value after it.
need_val() { [ "$1" -ge 2 ] || die "option $2 requires a value"; }

confirm() { # confirm "question" -> 0 on yes
  local a
  if [ ! -t 0 ] && [ ! -r /dev/tty ]; then return 1; fi
  printf '%s [y/N] ' "$1" >&2
  read -r a </dev/tty || return 1
  case "$a" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"; printf '%s' "$s"; }

# ---------------------------------------------------------------- names
# Agent Skills naming rules, applied to tools and skills alike:
# lowercase letters, digits, single hyphens, 1-64 chars, no leading/trailing hyphen.
valid_name() {
  case "$1" in ""|-*|*-|*--*) return 1 ;; esac
  [[ "$1" =~ ^[a-z0-9-]{1,64}$ ]]
}
slugify() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-64
}
ensure_home() { mkdir -p "$TK_TOOLS" "$TK_SKILLS" "$TK_DIST"; }

# ---------------------------------------------------------------- tools
tool_path()    { printf '%s/%s.sh' "$TK_TOOLS" "$1"; }
tool_exists()  { [ -f "$(tool_path "$1")" ]; }
require_tool() { tool_exists "$1" || die "no such tool: $1 (see: tk list)"; }
tool_names() {
  local f
  for f in "$TK_TOOLS"/*.sh; do
    [ -e "$f" ] || continue
    basename "$f" .sh
  done
}

# Metadata lives in the script header as "# @key: value" lines.
meta() { # meta <file> <key>  -> first value
  awk -v k="# @$2:" 'index($0,k)==1 { s=substr($0,length(k)+1); sub(/^[ \t]+/,"",s); print s; exit }' "$1"
}
meta_all() { # meta_all <file> <key> -> every value, one per line
  awk -v k="# @$2:" 'index($0,k)==1 { s=substr($0,length(k)+1); sub(/^[ \t]+/,"",s); print s }' "$1"
}
set_meta() { # set_meta <file> <key> <value>  (replace, or insert after @name)
  local f="$1" k="# @$2:" v="$3" tmp
  tmp="$(mktemp)"
  if grep -q "^# @$2:" "$f"; then
    awk -v k="$k" -v v="$v" 'index($0,k)==1 && !d { print k " " v; d=1; next } { print }' "$f" >"$tmp"
  else
    awk -v k="$k" -v v="$v" '{ print } index($0,"# @name:")==1 && !d { print k " " v; d=1 }' "$f" >"$tmp"
  fi
  cat "$tmp" >"$f"; rm -f "$tmp"   # cat keeps the file's mode/inode
}
norm_tags() { # "a, b  c" -> "a,b,c"
  printf '%s' "$1" | tr ' ' ',' | tr -s ',' | sed -E 's/^,//; s/,$//' | tr '[:upper:]' '[:lower:]'
}
tool_tags() { norm_tags "$(meta "$(tool_path "$1")" tags)" | tr ',' ' '; }
has_tag() { # has_tag <tool> <tag>
  case " $(tool_tags "$1") " in *" $2 "*) return 0 ;; esac
  return 1
}

# ---------------------------------------------------------------- templates
# render <template> KEY value [KEY value ...]  -> replaces {{KEY}} with value.
# Values may be multi-line and contain any characters.
render() {
  local tmpl="$1"; shift
  (
    while [ $# -ge 2 ]; do export "T_$1=$2"; shift 2; done
    awk '{
      for (k in ENVIRON) {
        if (k !~ /^T_/) continue
        key = "{{" substr(k, 3) "}}"; val = ENVIRON[k]; out = ""; s = $0
        while ((i = index(s, key)) > 0) { out = out substr(s, 1, i-1) val; s = substr(s, i + length(key)) }
        $0 = out s
      }
      print
    }' "$tmpl"
  )
}

json_esc() {
  printf '%s' "$1" | awk 'BEGIN{ORS=""} { gsub(/\\/,"\\\\"); gsub(/"/,"\\\""); gsub(/\t/,"\\t"); if (NR>1) print "\\n"; print }'
}

# ---------------------------------------------------------------- selection
# pick_tools -> prints chosen tool names, one per line. Uses fzf when present.
pick_tools() {
  local names n i sel
  names="$(tool_names)"
  [ -n "$names" ] || die "no tools yet (create one: tk new <name>)"
  if command -v fzf >/dev/null 2>&1; then
    printf '%s\n' "$names" | fzf -m --prompt='tools (TAB to multi-select)> ' \
      --preview "bash '$TK_ROOT/bin/tk' info {} 2>/dev/null" || true
    return 0
  fi
  i=0
  for n in $names; do
    i=$((i + 1))
    printf '%3d) %-24s %s\n' "$i" "$n" "$(meta "$(tool_path "$n")" description)" >&2
  done
  printf 'Select numbers (space-separated, ranges like 2-5 ok): ' >&2
  read -r sel </dev/tty || return 0
  local tok a b j
  for tok in $sel; do
    case "$tok" in
      *-*) a=${tok%-*}; b=${tok#*-} ;;
      *) a=$tok; b=$tok ;;
    esac
    j=0
    for n in $names; do
      j=$((j + 1))
      if [ "$j" -ge "$a" ] && [ "$j" -le "$b" ]; then printf '%s\n' "$n"; fi
    done
  done
}
