#!/bin/sh
# Rewrites old bake(1) statements for the new world Bake.
# Written by Claude (Claude Sonnet 5.6).
#
# usage: sh healbake.sh file        converted text on stdout
#        sh healbake.sh -i file...  in place, each original kept as file.orig
# Exits 1 when something is left to do by hand; stderr says where.

convert () {
  nonl=0
  [ -z "$(tail -c 1 "$1")" ] || nonl=1

  LC_ALL=C name=$1 awk -v nonl=$nonl '
    function say(n, message) { printf "%s:%d: %s\n", ENVIRON["name"], n, message | "cat >&2" }
    function leave(n, message) { say(n, message); left = 1 }
    function lines(t) { return gsub(/\n/, "\n", t) }

    # first unescaped word at or after from, 0 if none
    function find(word, from,    i) {
      while ((i = index(substr(s, from), word))) {
        i += from - 1
        if (substr(s, i - 1, 1) != "\\") return i
        from = i + 1
      }
      return 0
    }

    # the next thing old bake would take for a statement
    function head(from,    i) {
      while ((i = find("@BAKE", from)) && substr(s, i + 5, 1) !~ /^[ \t\r\v\f\n]$/) from = i + 5
      return i
    }

    # macros expand textually, so a variable has to step out of single quotes
    function var(v) { return q == "\047" ? "\047\"" v "\"\047" : v }
    function args() { return q == "" ? "\"$@\"" : q == "\"" ? "$*" : "\047\"$*\"\047" }
    function cc(compiler) { return compiler " $1 -o " var("${FILE%.*}") " " var("$FILE") " $2" }

    function translate(t,    o, k, m, r, c, e, depth) {
      q = ""
      for (k = 1; k <= length(t); k += m) {
        r = substr(t, k); c = substr(r, 1, 1); m = 1
        if (c == "\\") {
          if (match(r, "^\\\\" macro)) { o = o substr(r, 2, RLENGTH - 1); m = RLENGTH }
          else { o = o substr(r, 1, 2); m = 2 }
        } else if (q == "" && c == "#" && (k == 1 || substr(t, k - 1, 1) ~ /[ \t\n]/)) {
          e = index(r, "\n"); m = e ? e - 1 : length(r); o = o substr(r, 1, m)
        }
        else if (match(r, /^@CC:[!-~]+/)) { o = o cc(substr(r, 5, RLENGTH - 4)); m = RLENGTH }
        else if (r ~ /^@CC/)    { o = o cc("cc"); m = 3 }
        else if (r ~ /^@FILE/)  { o = o var("$FILE"); m = 5 }
        else if (r ~ /^\$@/)    { o = o var("$FILE"); m = 2 }
        else if (r ~ /^@SHORT/) { o = o var("${FILE%.*}"); m = 6 }
        else if (r ~ /^\$\*/)   { o = o var("${FILE%.*}"); m = 2 }
        else if (r ~ /^@ARGS/)  { o = o args(); m = 5 }
        else if (r ~ /^\$\+/)   { o = o args(); m = 2 }
        else if (r ~ /^@[{]/)   { depth = 1; m = 2 }   # expunge: keep the name only
        else if (c == "}" && depth) depth = 0
        else {
          if ((c == "\047" && q != "\"") || (c == "\"" && q != "\047")) q = q == "" ? c : ""
          o = o c
        }
      }
      return o
    }

    { s = s $0 "\n" }

    END {
      macro = "(@BAKE|@STOP|@FILE|@SHORT|@ARGS|@LINE|@RECURS|@RECUR|@CC|@[{]|\\$@|\\$[*]|\\$[+])"
      if (nonl) s = substr(s, 1, length(s) - 1)
      line = 1

      for (pos = 1; (at = index(substr(s, pos), "@BAKE")); pos = end) {
        at += pos - 1
        printf "%s", substr(s, pos, at - pos)
        line += lines(substr(s, pos, at - pos))

        c = substr(s, at + 5, 1)
        if (c !~ /^[ \t\r\v\f\n]$/ || substr(s, at - 1, 1) == "\\") {
          if (substr(s, at + 5) !~ /^(\+|\(\/bin\/sh -e\)|$)/)
            leave(line, "old bake ignores this mention, new bake will not")
          printf "@BAKE"; end = at + 5
          continue
        }

        body = at + 6
        nl = find("\n", body)   # a backslash continues the line
        if (!nl) nl = length(s) + 1
        stop = find("@STOP", body)
        other = head(body)
        multi = 0

        if (stop && stop < nl && !(other && other < stop)) end = stop
        else if (other && other < nl) {
          leave(line, "two statements on one line, not converted")
          printf "@BAKE"; end = at + 5
          continue
        }
        else if (stop && !(other && other < stop)) { end = stop; multi = 1 }
        else end = nl

        t = substr(s, body, end - body)
        if (index(t, "\n") || c == "\n") multi = 1
        bare = t; gsub("\\\\" macro, "", bare)
        out = ""

        if (t ~ /\$[{]?(FILE|BARE)/)
          say(line, "note: already uses $FILE or $BARE, left alone")
        else if (bare ~ /@(LINE|RECUR)|@(SHORT|ARGS):/)
          leave(line, "@LINE, @RECUR(S) and :N choices are not converted")
        else if (index(t, "\\@STOP"))
          leave(line, "a literal @STOP cannot be written in new bake")
        else {
          new = translate(t)
          strict = (multi || t ~ /;/) ? "(/bin/sh -e)" : ""   # old bake ran sh -e
          if (multi && end != stop) new = new " @STOP"
          if (new != t || strict != "" || multi)
            out = "@BAKE" strict (multi ? "+" : "") c new
        }

        printf "%s", out != "" ? out : substr(s, at, end - at)
        line += lines(substr(s, at, end - at))
      }

      printf "%s", substr(s, pos)
      close("cat >&2")
      exit left
    }
  ' < "$1"
}

inplace=0
while getopts i option; do
  case $option in
    i) inplace=1 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))

if [ $inplace = 0 ]; then
  [ $# = 1 ] || { echo "usage: $0 [-i] file..." >&2; exit 2; }
  convert "$1"
  exit
fi

[ $# -gt 0 ] || { echo "usage: $0 [-i] file..." >&2; exit 2; }
tmp=${TMPDIR:-/tmp}/healbake.$$
trap 'rm -f "$tmp"' EXIT
status=0

for file; do
  if [ -e "$file.orig" ]; then
    echo "$0: $file.orig exists, not converting '$file' again" >&2
    status=1
    continue
  fi
  (umask 077; convert "$file" > "$tmp")
  rc=$?
  [ $rc -le 1 ] || { status=$rc; continue; }
  [ $rc = 0 ] || status=1
  cmp -s "$tmp" "$file" && continue
  cp -p "$file" "$file.orig" && cat "$tmp" > "$file" || status=2
done

exit $status
