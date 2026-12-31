/* Copyright 2026 Bake Authors
 * SPDX-License-Identifier: GPL-3.0-only
 * --- No warranty.
 *
 * Build It With Bake: ./bake.pl -s 1 bake.l
 *
 * The canonical reference implementation of the Bake Draft RFC.
 * Implements Bake with a single-pass flex scanner.
 *
 * Should compile on the Moon, as long as the Moon has C99 and POSIX.
 * What a desolate Hellscape the Moon is.
 *
 * @BAKE flex $FILE && cc -o $BARE lex.yy.c "$@" && rm lex.yy.c # @STOP
 * @BAKE flex @FILE && cc -o @SHORT lex.yy.c @ARGS && rm lex.yy.c @STOP # oldbake
 *
 * - Dr. A. Cloud9 Wuz Hure.
 */

%top{
#define VERSION   "VERSION " "|2026|12|31|"
#define PER_DRAFT "DRAFT "   "|2026|12|30|"
#define _XOPEN_SOURCE 700 /* POSIX.1-2008 with XSI, for realpath */
}

%{
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define bake_error_code 125

#define CC(a)      "\033[" a "m"
#define CFgBg(a,b) "\033[" a ";" b "m"
#define CRESET     "0"
#define CBOLD      "1"
#define CUL        "4"
#define CRV        "7"          /* Fg<->Bg */
#define CBOLDRESET "22"
#define CULRESET   "24"
#define CRVRESET   "27"
#define FgBLACK    "30"
#define FgRED      "31"
#define FgGREEN    "32"
#define FgYELLOW   "33"
#define FgBLUE     "34"
#define FgMAGENTA  "35"
#define FgCYAN     "36"
#define FgRESET    "39"
#define BgBLACK    "40"
#define BgRED      "41"
#define BgGREEN    "42"
#define BgYELLOW   "43"
#define BgBLUE     "44"
#define BgMAGENTA  "45"
#define BgCYAN     "46"
#define BgRESET    "49"

#define GCCLIKE CFgBg(FgRED,CUL) "%s" CC(FgRESET) ":" CC(FgYELLOW) "%d" CC(FgRESET) ":" CC(CULRESET)
#define PROGNAME CC(CUL) CFgBg(FgBLACK,BgGREEN) "%s:" CC(CRESET)
#define COPTION(opt) CFgBg(CUL, FgYELLOW) opt CC(CRESET)
#define CFILE CC(CBOLD) "'%s'" CC(CBOLDRESET)

int no_color;

enum { OPERAND = 1, OPTION, LAST_OPTION };

int list_bit, dry_bit, quiet_bit;
long wanted;

/* state of the statement being lexed */
long statement_count;
int line, keeping;
size_t size;
FILE * script, * listing;
char * filename, * program;
char tempname [] = "/tmp/bake-transient.XXXXXX";

/* shell specification of the kept statement, NUL separated */
char words [BUFSIZ];
size_t used;
int nwords;

void fprintfc (FILE * out, const char * fmt, ...);
void warnc (const char * fmt, ...);
void errc (const char * fmt, ...);

void help (void);
long selection (const char * s);
void open_statement (void);
void show (FILE * out);
void keep_word (void);
int keep_text (size_t n);

/* a numbered selection needs nothing past its own statement */
#define end_statement(n) do { BEGIN INITIAL; if (keep_text (n)) { return 0; } } while (0)
%}

 /* spelled apart so that this file only holds the statements in its header */
CMD "@"BAKE

SPACE [ \t\r\f\v]
WORD  (\"(\\.|[^"\\\n])*\"|(\\[^ \t\n\r\f\v]|[^ \t\n\r\f\v()"\\])+)
SPEC  {SPACE}*({WORD}({SPACE}+{WORD})*{SPACE}*)?")"

%x SHELL HEAD MULTILINE OPTIONS SHORT_OPTIONS LONG_OPTIONS SELECT
%option nodefault noinput nounput noyywrap yylineno
%%

{CMD}"("/{SPEC} { open_statement (); BEGIN SHELL; }
{CMD}"("        { errc (GCCLIKE " Unmatched or malformed '('", filename, yylineno); }
{CMD}           { open_statement (); BEGIN HEAD; }
[^@]+|@         { ; }

<SHELL>{
{WORD} { keep_word (); }
")"    { BEGIN HEAD; }
(.|\n) { ; }
}

<HEAD>{
"+"          { BEGIN MULTILINE; }
\n           { end_statement (0); }
<<EOF>>      { end_statement (0); return 0; }
[^+\n][^\n]* {
  char * stop = strstr (yytext, "@STOP");
  end_statement (stop ? (size_t) (stop - yytext) : (size_t) yyleng);
}
}

<MULTILINE>{
"@STOP" { end_statement (yyleng - 5); }
[^@]+|@ { yymore (); }
<<EOF>> { errc (GCCLIKE " '+' without '@STOP'", filename, line); }
}

<OPTIONS>{
"-"/[^-]    { BEGIN SHORT_OPTIONS; }
"--"/(.|\n) { BEGIN LONG_OPTIONS; }
"--"        { return LAST_OPTION; }
(.|\n)      { return OPERAND; }
<<EOF>>     { return OPERAND; }
}

<SHORT_OPTIONS>{
s      { BEGIN SELECT; }
h      { help (); }
l      { list_bit = 1; }
n      { dry_bit = 1; }
q      { quiet_bit = 1; }
 (.|\n) { errc ("Unknown option '" COPTION("-%c") "'", *yytext); }
}

<LONG_OPTIONS>{
help             { help (); }
list             { list_bit = 1; }
dry-run          { dry_bit = 1; }
quiet            { quiet_bit = 1; }
select           { BEGIN SELECT; }
select=/(.|\n)+  { BEGIN SELECT; }
 (.|\n)+          { errc ("Unknown option " COPTION("'--%s'"), yytext); }
}

<SELECT>(.|\n)+ { wanted = selection (yytext); BEGIN OPTIONS; return OPTION; }
<SHORT_OPTIONS,LONG_OPTIONS,SELECT><<EOF>> { return OPTION; }
%%

const char * skip_color (const char * s)
{ while (s [0] == '\033' && s [1] == '[')
    { s += strcspn (s, "m");
      s += *s == 'm';
    }

  return s;
}

/* the core: NO_COLOR drops color from the format, never from the arguments */
void vfprintfc (FILE * out, const char * fmt, va_list ap)
{ char plain [strlen (fmt) + 1], * p = plain;

  for (const char * s = fmt; ; )
    { if (no_color)
        { s = skip_color (s); }

      if (!*s)
        { break; }

      *p++ = *s++;
    }

  *p = '\0';
  vfprintf (out, plain, ap);
}

void fprintfc (FILE * out, const char * fmt, ...)
{ va_list ap;

  va_start (ap, fmt);
  vfprintfc (out, fmt, ap);
  va_end (ap);
}

void printfc (const char * fmt, ...)
{ va_list ap;

  va_start (ap, fmt);
  vfprintfc (stdout, fmt, ap);
  va_end (ap);
}

/* err(3) rebuilt, as in dwm: a format ending in ':' gets the errno text */
void vwarnc (const char * fmt, va_list ap)
{ int code = errno;
  char last = 0;

  for (const char * s = skip_color (fmt); *s; s = skip_color (s + 1))
    { last = *s; }

  fprintfc (stderr, CFgBg(BgRED,CUL) "%s" CC(BgRESET) ":" CC(CULRESET) " ", program);
  vfprintfc (stderr, fmt, ap);

  if (last == ':')
    { fprintfc (stderr, " %s", strerror (code)); }

  fputc ('\n', stderr);
}

void warnc (const char * fmt, ...)
{ va_list ap;

  va_start (ap, fmt);
  vwarnc (fmt, ap);
  va_end (ap);
}

void errc (const char * fmt, ...)
{ va_list ap;

  va_start (ap, fmt);
  vwarnc (fmt, ap);
  va_end (ap);
  exit (bake_error_code);
}

void help (void)
{
  #define BAKE_STATEMENT(a) CC(CUL) CFgBg(FgBLACK,BgGREEN) a CC(CRESET)
  #define ENVVAR(a) CC(CRV) "envvar" CC(CRVRESET) "(" CC(CBOLD) a CC(CBOLDRESET) ")"
  printfc(CFgBg(CBOLD,CUL) "%s" CC(CULRESET) " " CC(CUL) VERSION CC(CRESET) " " CC(BgMAGENTA) "Flex Edition" CC(BgRESET) " " CC(CBOLD) "per " CC(CUL) PER_DRAFT CC(CRESET) "\n"
          CC(FgGREEN) "> Was he the one who created it, or was it created by his creation?" CC(CRESET) "\n\n"
          CC(CUL) "bake [-hlnqs] [-s <n>] [--] <FILENAME> [ARGS...]" CC(CULRESET) "\n\n"
          COPTION("-l --list")       "        List available statements, then stop.\n"
          COPTION("-n --dry-run")       "     Print the commands that would be executed, but do not execute them.\n"
          COPTION("-q --quiet")       "       No Bake-related Output.\n"
          COPTION("-s --select <N>")       "  run the "COPTION("<N>") "th statement. " COPTION("-s -1") " refers to the last.\n"
          COPTION("-h --help")       "        A lackluster manpage.\n"
          /*                          \ *^^^^ "  */
          /*                         _.  @ * .  */
          /*                       .<****  ."  */
          /*                       /______"   */
          "\n"
          ENVVAR("BAKE_SELECT") " is used when " COPTION("-s") " is absent.\n"
          "If no default selection is provided, then we to run the first and only Bake statement, otherwise Bake asks.\n"
          "\n"
          "Examples:\n"
          "\t" BAKE_STATEMENT("@""BAKE") " cc $FILE -o $BARE " BAKE_STATEMENT("@""STOP") " anywhere in a file\n\n"
          "\t" BAKE_STATEMENT("@""BAKE+") "\n"
          "\t\techo do anything now\n"
          "\t" BAKE_STATEMENT("@STOP") "\n\n"
          "\t" BAKE_STATEMENT("@""BAKE(tclsh)") " puts \"And it was...\"\n"
          "\n"
          "Internally, Bake always sets these useful environment variables:\n"
          ENVVAR("FILE") " provides the exact local filename\n"
          ENVVAR("BARE") " provides the same as FILE, up to its first dot when there is something either side of it.\n"
          "\n"
          "See " BAKE_STATEMENT("bake(1)") "\n"
          ,program);
  exit (0);
}

long selection (const char * s)
{ char * end;
  long n = strtol (s, &end, 10);

  if (!(isdigit ((unsigned char) *s) || *s == '-' || *s == '+') || *end)
    { errc ("Invalid selection " CFgBg(CUL, CBOLD) "'%s'" CC(CRESET), s); }

  if (n == 0)
    { errc ("zero index not supported, please try " CFgBg(CUL, CBOLD) "1" CC(CRESET) " instead."); }

  if (n < -1)
    { errc ("Negative index less than " CFgBg(CUL, CBOLD) "-1" CC(CRESET) " not supported."); }

  return n;
}

/* statement functions */

/* what every line bake says about the kept statement looks like */
void show (FILE * out)
{ int c, last = 0;

  fprintfc (out, PROGNAME " " CC(CUL), program);

  if (list_bit)
    { fprintfc (out, GCCLIKE CFgBg(CUL,BgBLUE) "s=%ld" CC(BgRESET) ":" CC(CULRESET) " ", filename, line, statement_count); }

  rewind (script);

  while ((c = getc (script)) != EOF)
    { if (last == '\n')
        { fprintfc (out, PROGNAME " ", program); }

      putc (last = c, out);
    }

  if (last != '\n')
  { fprintfc (out, CC(CRESET) "\n"); }
}

void open_statement (void)
{ /* a second statement and no selection: list from the first, run nothing */
  if (statement_count == 1 && !wanted && !list_bit)
    { list_bit = 1;
      listing = stderr;
      unlink (tempname);
      show (listing);
    }

  ++statement_count;
  line = yylineno;

  /* for -1 every statement is kept, each over the last */
  keeping = wanted <= 0 || statement_count == wanted;

  if (keeping)
    { used = nwords = 0; }
}

/* drops real quotes, then escape marks */
void keep_word (void)
{ const char * s = yytext, * end = yytext + yyleng;

  if (!keeping)
    { return; }

  if (yyleng >= 2 && *s == '"' && end [-1] == '"')
    { ++s, --end; }

  if ((size_t) (end - s) >= sizeof words - used)
    { errc (GCCLIKE " Shell specification is way too long.", filename, line); }

  for (; s < end; ++s)
    { if (*s == '\\' && s + 1 < end && s [1] && strchr ("\"\\()", s [1]))
        { ++s; }

      words [used++] = *s;
    }

  words [used++] = '\0';
  ++nwords;
}

/* returns whether reading can stop here */
int keep_text (size_t n)
{ if (!keeping)
    { return 0; }

  rewind (script);
  size = n;

  if (ftruncate (fileno (script), 0) || fwrite (yytext, 1, n, script) != n || fflush (script))
    { errc ("Cannot write the temporary file:"); }

  if (list_bit && wanted >= 0)
    { show (listing); }

  return wanted > 0;
}

/* bake functions */

FILE * fopen_error (const char * name)
{ FILE * fp = fopen (name, "r");

  if (!fp)
  { errc ("Could not open " CFILE ":", name); }

  return fp;
}

/* enters the directory of the real file, returns its name from in there */
char * change_directory (char * name)
{ static char path [PATH_MAX];
  struct stat info;

  if (stat (name, &info))
    { return name; } /* opening it will say what is wrong */

  if (S_ISDIR (info.st_mode))
    { errc (CFILE " is a directory.", name); } /* its over */

  if (!S_ISREG (info.st_mode)) /* streams have no home */
    { return name; }

  if (!realpath (name, path))
    { errc ("Could not resolve " CFILE ":", name); }

  char * slash = strrchr (path, '/');
  *slash = '\0';

  if (chdir (*path ? path : "/"))
    { errc ("Cannot enter " CFILE ":", path); }

  return slash + 1;
}

static void discard (void) { unlink (tempname); }

signed main (int ac, char ** av)
{ int saved = -1, status = 0;

  program = strrchr (*av, '/');
  program = program ? program + 1 : *av;

  const char * plain = getenv ("NO_COLOR");
  no_color = plain && *plain;
  listing = stdout;

  BEGIN OPTIONS;

  for (++av, --ac; ac > 0; ++av, --ac)
    { YY_BUFFER_STATE buffer = yy_scan_string (*av);
      int seen = yylex ();

      yy_delete_buffer (buffer);

      if (seen == OPERAND)
        { break; }

      if (seen == LAST_OPTION)
        { ++av, --ac;
          break;
        }

      if (YY_START != SELECT)
        { BEGIN OPTIONS; }
    }

  if (YY_START == SELECT)
    { errc ("Missing argument for select."); }

  if (quiet_bit && !list_bit)
    { int null = open ("/dev/null", O_WRONLY);
      saved = dup (STDERR_FILENO);

      if (null < 0 || saved < 0 || dup2 (null, STDERR_FILENO) < 0)
      { errc ("Cannot be " COPTION("quiet") "."); }

      close (null);
    }

  if (ac <= 0)
    { errc ("No filename provided."); }

  const char * fallback = getenv ("BAKE_SELECT");

  if (!wanted && fallback && *fallback)
    { wanted = selection (fallback); }

  if (strcmp (*av, "-"))
    { filename = change_directory (*av);
      yyin = fopen_error (filename);
    }
  else
    { filename = *av;
      yyin = stdin;
    }

  /* only a shell needs a named file, so a broken -l pipe leaves nothing behind */
  if (list_bit || dry_bit)
    { script = tmpfile (); }
  else
    { int fd = mkstemp (tempname);

      if (fd >= 0 && !atexit (discard))
        { script = fdopen (fd, "w+"); }
    }

  if (!script)
    { errc ("Cannot acquire a temporary file:"); }

  yyrestart (yyin); /* the arguments went through the same lexer */
  yylineno = 1;
  BEGIN INITIAL;
  yylex ();

  if (yyin != stdin)
    { fclose (yyin); }

  if (!statement_count)
    { errc ("No Bake statement in " CFILE, filename); }

  if (wanted > statement_count)
  { errc ("Selection " CFgBg(CUL,FgRED) "%ld" CC(CRESET) " is out of range, " CFILE " has " CFgBg(CUL,FgBLUE) "%ld" CC(CRESET) ".",
          wanted, filename, statement_count);
  }

  if (list_bit)
    { if (wanted < 0)
        { show (listing); }

      return listing == stderr ? bake_error_code : 0;
    }

  show (stderr);

  if (!size)
    { warnc ("The Bake statement is empty."); }

  if (dry_bit)
    { return 0; }

  if (fclose (script))
    { errc ("Cannot write the temporary file:"); }

  /* RFC: BARE is FILE up to its first dot, when there is something either side */
  size_t stem = strcspn (filename, ".");

  setenv ("FILE", filename, 1);

  if (stem && filename [stem] && filename [stem + 1])
    { filename [stem] = '\0'; }

  setenv ("BARE", filename, 1);
  unsetenv ("BAKE_SELECT");

  /* <shell> <shell args> <text> [PASS-IN ARGUMENTS] */
  int head = nwords ? nwords : 1;
  char * command [head + ac + 1], * word = words;

  command [0] = "/bin/sh";

  for (int i = 0; i < nwords; ++i, word += strlen (word) + 1)
    { command [i] = word; }

  command [head] = tempname;

  for (int i = 1; i <= ac; ++i) /* av [ac] is the terminator */
    { command [head + i] = av [i]; }

  fprintfc (stderr, CFgBg(BgMAGENTA,CUL) "puts:" CC(CRESET) "\n");
  fflush (NULL);

  pid_t child = fork ();

  if (child == 0)
    { if (saved >= 0)
        { dup2 (saved, STDERR_FILENO);
          close (saved);
        }

      execvp (command [0], command);

      int code = errno == ENOENT ? 127 : 126;

      if (!quiet_bit)
        { warnc ("Cannot execute " CFILE, command [0]); }

      _exit (code);
    }

  /* let the shell take the ^C, so the temporary file still gets removed */
  signal (SIGINT, SIG_IGN);
  signal (SIGQUIT, SIG_IGN);

  if (child < 0 || waitpid (child, &status, 0) < 0)
    { errc ("Cannot run the shell:"); }

  return WIFSIGNALED (status) ? 128 + WTERMSIG (status) : WEXITSTATUS (status);
}
