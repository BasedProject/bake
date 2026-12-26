#!/usr/bin/perl

use strict;
use warnings;
use feature 'signatures';
no warnings 'experimental::signatures';
use Getopt::Long qw(GetOptions Configure);
use Cwd qw(abs_path);
use File::Basename qw(basename dirname);
use File::Temp qw(tempfile);
use Errno qw(ENOENT EACCES);

my $prog = 'bake';

my $list    = 0;
my $dry_run = 0;
my $quiet   = 0;
my $select  = undef;

my @args;
my %env;

my $fail_exit_code           = 125;
my $not_executable_exit_code = 126;
my $not_found_exit_code      = 127;

# schema = ({ shell => '/bin/sh', command => '...', long => 0|1, line => N })
my @bake_statements = ();

# Read BAKE_SELECT up front. It is never passed to the shell.
my $bake_select = $ENV{BAKE_SELECT};

# Statement grammar from the RFC, as one regex.
#   short: @BAKE[(shell)] <ws> text-to-end-of-line
#   long:  @BAKE[(shell)]+ text @STOP
my $BAKE_RE = qr{
    \@BAKE
    (?: \( ( (?: [^)\\] | \\x[0-9A-Fa-f]{1,2} )* ) \) )?
    (?:
        ( \+ ) ( .*? ) \@STOP
      | [ \t\x0B] ( [^\n]* )
    )
}xs;

# --- Color
my $use_color = !(defined $ENV{NO_COLOR} && length $ENV{NO_COLOR});

my $italic = $use_color ? "\033[3m" : '';
my $bold   = $use_color ? "\033[1m" : '';
my $reset  = $use_color ? "\033[0m" : '';

my $black          = $use_color ? "\033[30m" : '';
my $red            = $use_color ? "\033[31m" : '';
my $green          = $use_color ? "\033[32m" : '';
my $yellow         = $use_color ? "\033[33m" : '';
my $blue           = $use_color ? "\033[34m" : '';
my $magenta        = $use_color ? "\033[35m" : '';
my $cyan           = $use_color ? "\033[36m" : '';
my $white          = $use_color ? "\033[37m" : '';

# --- Output

# Prints the message verbatim, prefixing every line as the RFC requires.
sub bake_say($msg) {
    return if $quiet;
    print STDERR "$prog: $_\n" for split /\n/, $msg, -1;
}

sub bake_fail($msg, $code = $fail_exit_code) {
    bake_say($msg);
    exit $code;
}

# Route Getopt and Perl warnings through bake_say so -q silences them too.
$SIG{__WARN__} = sub {
    my ($w) = @_;
    $w =~ s/\n\z//;
    bake_say($w);
};

# --- Cli
sub usage_text() {
    return <<"EOF";
${bold}Usage:${reset} ${bold}${red}${prog}${reset} ${yellow}\[options]${reset} ${magenta}[--]${reset} ${green}<filename>${reset} ${blue}\[arguments]${reset}

  ${yellow}-h${reset}, ${yellow}--help${reset}       Show this help and exit.
  ${yellow}-l${reset}, ${yellow}--list${reset}       List the ${cyan}\@BAKE${reset} statements in ${green}<filename>${reset} to stdout and exit.
  ${yellow}-n${reset}, ${yellow}--dry-run${reset}    Validate and select a statement, but do not run a shell.
  ${yellow}-q${reset}, ${yellow}--quiet${reset}      Suppress all of ${bold}${red}Bake${reset}'s own stderr output.
  ${yellow}-s${reset}, ${yellow}--select${reset} ${blue}N${reset}   Select statement ${blue}N${reset} (negative counts from the end).
  ${magenta}--${reset}               End of options.


  ${bold}A ${red}Bake${reset}${bold} statement might be to the form:${reset}
    ${cyan}\@BAKE${reset} echo Hello World
    ${cyan}\@BAKE${reset}(tclsh) puts Hello World
    ${cyan}\@BAKE${reset}${yellow}+${reset}
        echo Hello World
        ${cyan}\@STOP${reset}
    ${cyan}\@BAKE${reset}(tclsh)${yellow}+${reset}
        puts Hello World
        ${cyan}\@STOP${reset}


  ${bold}Environment:${reset}
    ${bold}${green}\$FILE${reset}        : name of the current file
    ${bold}${green}\$BARE${reset}        : name of the current file with extensions stripped
           
    ${bold}${green}\$BAKE_SELECT${reset} : environment variable giving a default value to ${yellow}--select${reset}

  
  ${bold}For the full documentation consult the manual.${reset}
EOF
}

Configure('require_order', 'bundling');

GetOptions(
    'h|help' => sub {
        print STDOUT usage_text();
        exit 0;
    },
    'l|list'     => \$list,
    'n|dry-run'  => \$dry_run,
    'q|quiet'    => \$quiet,
    's|select=s' => \$select,
) or exit $fail_exit_code;

# --- Helpers

# Resolves symlinks, then changes into the directory that holds the file
# and returns the file's basename. Terminates on any case it cannot handle.
sub chdir_to_parent($path) {
    my $real = abs_path($path)
        // bake_fail("cannot resolve '$path': $!");
    bake_fail("'$path' is a directory; Bake needs a file") if -d $real;
    bake_fail("'$path' is not a regular file")             unless -f $real;
    my $dir = dirname($real);
    chdir $dir or bake_fail("cannot enter '$dir': $!");
    return basename($real);
}

sub bare_name($file) {
    (my $bare = $file) =~ s/^([^.]+?)\..+$/$1/;
    return $bare;
}

sub decode_escapes($text) {
    $text =~ s/\\x([0-9A-Fa-f]{1,2})/chr(hex($1))/ge;
    return $text;
}

sub collect_bake_statements($filename) {
    open my $fh, '<:raw', $filename
        or bake_fail("cannot read '$filename': $!");
    my $text = do { local $/; <$fh> } // '';
    close $fh;

    my @found;
    while ($text =~ /$BAKE_RE/g) {
        my ($spec, $plus, $long_body, $short_body) = ($1, $2, $3, $4);
        my $pos     = $-[0];
        my $is_long = defined $plus;
        push @found, {
            shell   => (defined $spec && length $spec) ? decode_escapes($spec) : '/bin/sh',
            command => $is_long ? $long_body : $short_body,
            long    => $is_long ? 1 : 0,
            line    => 1 + (substr($text, 0, $pos) =~ tr/\n//),
        };
    }
    return @found;
}

# Returns undef for unset or empty; dies on anything malformed.
sub parse_selection($raw, $origin) {
    return unless defined $raw && length $raw;
    bake_fail("$origin must be a non-zero integer, got '$raw'")
        unless $raw =~ /\A[+-]?\d+\z/;
    my $n = $raw + 0;
    bake_fail("$origin must not be 0") if $n == 0;
    return $n;
}

# Maps a 1-based (or negative, from the end) selection to a 0-based index.
sub pick_index($n, $count, $origin) {
    my $idx = $n > 0 ? $n - 1 : $count + $n;
    bake_fail("$origin selects statement $n, but there are only $count")
        if $idx < 0 || $idx >= $count;
    return $idx;
}

sub format_statement_list($stmts) {
    my @out;
    for my $i (0 .. $#{$stmts}) {
        my $s     = $stmts->[$i];
        my $num   = ($i + 1) . '. ';
        my $pad   = ' ' x length $num;
        my @body  = $s->{long}
            ? ('@BAKE+', split(/\n/, $s->{command}, -1), '@STOP')
            : ("\@BAKE $s->{command}");
        push @out, $yellow . $num . $reset . shift(@body);
        push @out, "$pad$_" for @body;
    }
    return @out;
}

# Shared by --list (stdout) and the multi-statement error (stderr).
# Returns lines without prefixes; the caller decides where they go.
sub selection_report($stmts, $selection) {
    my $many = @{$stmts} > 1;
    my @lines = (
        ($many
            ? "${green}Multiple${reset} Bake statements were found."
            : "${green}Only one${reset} Bake statement was found."),
        (defined $selection && length $selection
            ? "Your BAKE_SELECT is set to ${blue}'$selection'${reset}."
            : "You have no default set through ${red}BAKE_SELECT${reset}."),
    );
    push @lines, format_statement_list($stmts);
    return @lines;
}

# Runs one statement. Returns the exit code to report.
sub execute_bake_statement($dry_run, $shell, $command, $environment, @pass_in) {
    return 0 if $dry_run;

    my ($fh, $tmp) = tempfile(UNLINK => 1);
    binmode $fh;
    print {$fh} $command or bake_fail("cannot write temporary file: $!");
    close $fh            or bake_fail("cannot write temporary file: $!");

    local %ENV = %{$environment};
    my @shell_argv = split ' ', $shell;
    my $rc = system(@shell_argv, $tmp, @pass_in);

    if ($rc == -1) {
        my $err = $!;
        bake_say("cannot run '$shell_argv[0]': $err");
        return $not_found_exit_code      if $err == ENOENT;
        return $not_executable_exit_code if $err == EACCES;
        return $fail_exit_code;
    }
    return 128 + ($rc & 127) if $rc & 127;   # killed by signal
    return $rc >> 8;
}

# --- Core

my $filename = shift @ARGV;
if (!defined $filename) {
    print STDERR usage_text() unless $quiet;
    exit $fail_exit_code;
}
bake_fail("reading from '-' is not supported") if $filename eq '-';
@args = @ARGV;

my $file = chdir_to_parent($filename);

%env = %ENV;
delete $env{BAKE_SELECT};
$env{FILE} = $file;
$env{BARE} = bare_name($file);

@bake_statements = collect_bake_statements($file);

if (!@bake_statements) {
    bake_fail("no \@BAKE statement found in '$file'");
}

# -s overrides BAKE_SELECT.
my $effective = $select // $bake_select;
my $origin    = defined $select ? '-s' : 'BAKE_SELECT';

if ($list) {
    print STDOUT "$_\n" for selection_report(\@bake_statements, $effective);
    exit 0;
}

my $n = parse_selection($effective, $origin);

my $idx;
if (defined $n) {
    $idx = pick_index($n, scalar @bake_statements, $origin);
} elsif (@bake_statements == 1) {
    $idx = 0;   # a single statement may run without a selection
} else {
    bake_say(join("\n",
        selection_report(\@bake_statements, $effective),
        'Select one with -s N or set BAKE_SELECT=N.',
    ));
    exit $fail_exit_code;
}

my $stmt = $bake_statements[$idx];
bake_say("warning: empty \@BAKE statement at line $stmt->{line}")
    if $stmt->{command} eq '' && !$dry_run;

exit execute_bake_statement(
    $dry_run, $stmt->{shell}, $stmt->{command}, \%env, @args
);
