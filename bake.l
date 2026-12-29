/* Copyright 2026 Bake Authors
 * SPDX-License-Identifier: GPL-3.0-only
 * @BAKE flex @FILE && gcc -o @SHORT lex.yy.c @ARGS && rm lex.yy.c @STOP
 * @BAKE(/bin/bash) flex $FILE && cc -o $BARE lex.yy.c "$@" && rm lex.yy.c
 */

%{
#define debug 1
#define bake_error_code 125

#define bake_x_ec(mode, error_code, fmt, ...) mode(error_code, fmt, ##__VA_ARGS__)
#define bake_x(mode, fmt, ...) bake_x_ec(mode, bake_error_code, fmt, ##__VA_ARGS__)

typedef struct { size_t select; int list_bit; char * shell; } bake_t;

enum { ITS_FINE = 0; DROP_DEAD_AND_DIE = 105; YOU_GO_ON_AND_ON = 20919; CANT_COUNT_BUDDY = 3361; JUST_ONE_MORE = 9999; }
%
}
CMD @BAKE

%x FOUND
%option reentrant nodefault noinput nounput noyywrap
%%

<INITIAL>{
{CMD} { BEGIN FOUND; }
(.|\n) { ; }
<<EOF>> { return 127; }
}

<FOUND>{
(.|\n) { ECHO; }
@STOP  { return ITS_FINE; }
}

<OPTIONS>{
(.|\n) { return ITS_FINE; }
^- { BEGIN SHORT_OPTIONS; }
^--+ { BEGIN LONG_OPTIONS; }
^--$ { return ITS_FINE; }
}

<SHORT_OPTIONS>{
s { BEGIN SELECT; }
h { help(); }
l { yyextra->list_bit = 1; }
n { yyextra->dry_bit = 1; }
q { yyextra->quiet_bit = 1; }
(.|\n) { return DROP_DEAD_AND_DIE; }
}

<LONG_OPTIONS>{
select { BEGIN SELECT; }
help$ { help(); }
list$ { yyextra->list_bit = 1; }
dry-run$ { yyextra->dry_bit = 1; }
quiet$ { yyextra->quiet_bit = 1; }
(.|\n) { return YOU_GO_ON_AND_ON; }
}

<SELECT>{
^=?[0-9]+ { yyextra->select = strtol(yytext, NULL, 10); }
(.|\n) { return CANT_COUNT_BUDDY; }
<<EOF>> { return JUST_ONE_MORE; } /* Please BEGIN again on Narg. Needs tracking mechanism. */
}
%%


#include <stdio.h>
#include <stddef.h>
#include <unistd.h>
#include <limits.h>
#include <err.h>
#include <sys/wait.h>

int strneq (const char * s1, const char * s2, size_t n)
{ return ! strncmp (s1, s2, n);
}

int streq (const char * s1, const char * s2)
{ return ! strcmp (s1, s2);
}

int change_directory (const char * filename)
{ if (! filename)
    { return (-1); }

  size_t count;
  if (! (count = (ptrdiff_t) strrchr (filename, '/')))
    { return ( 0); }

  count -= (ptrdiff_t) filename;

  char to [PATH_MAX];
  memcpy (to, filename, count);

  to[count] = 0;

  if (debug)
    { warnx ("chdir(%lu:\"%s\")\n", count, to); }

  return (-chdir(to)); /* -1 -> 1 */
}

FILE * fopen_or_err(const char * filename, const char * mode) {
  FILE * fp = fopen(filename, mode);

  if (!fp)
  { bake_x(err, "Could not open '%s'", filename); }

  return fp;
}

size_t bare (const char * filename) {
  const char * t = filename;

  if (!t)
    { goto nomatch; }

  while (*t)
    { if (*t == '.')
        { break; }
      ++t;
    }

  if ((filename == t && *t == '.') || *t != '.')
    { goto nomatch; }

  return filename - t;

  nomatch:
  return strlen(filename);
}

[[noreturn]] void help (void)
{ bake_x_ec (errx, 0, "Was he the one who created it, or was it created by his creation?");
}

signed main (int ac, char ** av)
{ size_t select = 0;
  int list_bit = 0, dry_bit = 0, quiet_bit = 0;

  char * filename = NULL;

  FILE * stdout_permanent = stdout;
  FILE * stderr_permanent = stderr;
  FILE * devnull_permanent = fopen_or_err("/dev/null", "w");

  check:
  while (++av, --ac)
  { if (av [0][0] == '-')
      { if (debug)
          { warnx ("OPT:%s\n", av [0]); }
        ++av [0];
        do switch (av [0][0])
          { case '-':
              while (av[0][0] == '-') { ++av[0]; } /* ---help */
              if (av [0][0])
                { goto longopts; }
            terminal: {
              ++av; --ac;
              goto start;
            }
            case 'h': help: help();
            case 'l': list: list_bit = 1; break;
            case 'n': dry_run: dry_bit = 1; break;
            case 'q': quiet: quiet_bit = 1; break;
            case 's': select:
              if (*++av[0] == '=') ++av[0]; /* s=100 <=> s100 */
              select = strtol(av[0], NULL, 10);
              if (!select)
                { ++av, --ac;   /* missing check */
                  if (!ac)
                    { bake_x(errx, "(-s[=]<N>|--select[=]<N>). 1 for the first.");
                    }
                  select = strtol(av[0], NULL, 10);
                }
              goto check;
            case 000: goto start;
            default: bake_x (errx, "No such option: '%c'\n", av [0][0]);
            subpar: bake_x (errx, "No such option: '%s'\n", av [0] - 2);
          } while (*++av [0]);
        continue;
      longopts: {
        if (0);
        else if (streq (av [0], "help")) { goto help; }
        else if (streq (av [0], "list")) { goto list; }
        else if (streq (av [0], "dry-run")) { goto dry_run; }
        else if (streq (av [0], "quiet")) { goto quiet; }
        else if (strneq (av [0], "select", strlen ("select")))
          { av [0] += strlen ("select");
            if (av [0][0] == '=' || av [0][0] == '\0')
              { goto select; }
            av [0] -= strlen ("select");
            /* warnx ("You probably meant --select"); */
          }
        goto subpar;
      }
      }
    goto start;
  }

  start: {

    if (quiet_bit)
      { stderr = devnull_permanent; }

    filename = streq(av [0], "-") ? "/dev/stdin" : av [0];

    if (!filename)
      { bake_x(errx, "No filename provided."); }

    FILE * bakefile = fopen_or_err(filename, "rb");

    char tempname [] = "/tmp/bake-transient.XXXXXX";
    FILE * tempfile = fdopen (mkstemp (tempname), "wb+");

    if (!tempfile)
      { bake_x (err, "Cannot acquire a temporary file."); }

    if (debug)
      { warnx ("LB%d NB%d QB%d SELECTION=%ld\n"
               "Filename: %s\n", list_bit, dry_bit, quiet_bit, select, filename); }

    bake_t bake = (bake_t) { .select = select, .list_bit = list_bit, .shell = "/bin/sh" };

    yyscan_t scanner;
    yylex_init (&scanner);
    yyset_in (bakefile, scanner);
    yyset_out (tempfile, scanner);
    int rc = yylex (scanner);
    yylex_destroy (scanner);

    const char * baketext = yyget_text (scanner);
    size_t baketext_length = yyget_leng (scanner);

    rewind(tempfile);

    if (bake.list_bit)
      { dry_bit = 1; }

    fclose(bakefile);
    fclose(tempfile);
    fclose(devnull_permanent);

    stdout = stdout_permanent;
    stderr = stderr_permanent;

    int status = 0;

    if (dry_bit)
      { goto clean; }

    av [0] = tempname;
    setenv ("FILE", filename, 1);
    filename [bare (filename)] = '\0';
    setenv ("BARE", filename, 1);

    if (debug)
      { warnx("FILE '%s' <-> BARE '%s'\n", getenv("FILE"), getenv("BARE")); }

    if (fork() == 0)
    { execvp(bake.shell, --av); }

    wait(&status);

  clean:
    unlink(tempname);
    return (status);
  }
}
