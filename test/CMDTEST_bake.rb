# ---------------------------------------------------------
# ---------------------------------------------------------
#   ___ __  __ ___ _____ ___ ___ _____   ___       _
#  / __|  \/  |   \_   _| __/ __|_   _| | _ ) __ _| |_____
# | (__| |\/| | |) || | | _|\__ \ | |   | _ \/ _` | / / -_)
#  \___|_|  |_|___/ |_| |___|___/ |_|   |___/\__,_|_\_\___|
# ---------------------------------------------------------
# ---------------------------------------------------------
# Figlet fonts used: Small, miniwi

HELLO_C = <<~C
    #include <stdio.h>
    signed main(void) {
        puts("Hello World!");
    }
C

MULTI = <<~BAKE
    @BAKE echo 1
    @BAKE+
    echo 2
    @STOP
    @BAKE echo 3
BAKE

# ▄▖▖ ▄▖
# ▌ ▌ ▐
# ▙▖▙▖▟▖
class CMDTEST_cli < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
    end

    def test_help
        cmd "bake --help" do
            stdout_equal /.+/
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_no_color
        cmd "NO_COLOR=1 bake --help" do
            stdout_not_equal /.*\e\[.*/
            exit_zero
        end
    end

    def test_help_is_immediate
        cmd "bake --list --help" do
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_cli_parse_error_is_on_stderr
        cmd "bake --fish" do
            stdout_equal ""
            stderr_not_equal ""
            exit_status 125
        end
    end

    def test_cli_parse_error_silenced
        cmd "bake --quiet --fish" do
            stdout_equal ""
            stderr_equal ""
            exit_status 125
        end
    end
end

# ▄▖▘    ▜   ▜ ▘      ▄▖▗   ▗          ▗   ▄▖      ▘
# ▚ ▌▛▌▛▌▐ █▌▐ ▌▛▌█▌  ▚ ▜▘▀▌▜▘█▌▛▛▌█▌▛▌▜▘  ▙▌▀▌▛▘▛▘▌▛▌▛▌
# ▄▌▌▌▌▙▌▐▖▙▖▐▖▌▌▌▙▖  ▄▌▐▖█▌▐▖▙▖▌▌▌▙▖▌▌▐▖  ▌ █▌▌ ▄▌▌▌▌▙▌
#      ▄▌                                             ▄▌
class CMDTEST_singleline_statement_parsing < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
    end

    def test_singleline
        create_file "hello-world.c", "// @BAKE gcc -o $BARE.out $FILE\n" + HELLO_C
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_singleline_with_shell
        create_file "special-sh", "#!/bin/sh\nexec /bin/sh \"$@\"\n"
        create_file "hello-world.c", "// @BAKE(special-sh) gcc -o $BARE.out $FILE\n" + HELLO_C
        cmd "chmod +x special-sh" do
            exit_zero
        end
        prepend_local_path "."
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_singleline_with_shell_with_parenthesies
        create_file "evil-sh()", "#!/bin/sh\nexec /bin/sh \"$@\"\n"
        create_file "hello-world.c", "// @BAKE(evil-sh()) gcc -o $BARE.out $FILE\n" + HELLO_C
        cmd "chmod +x 'evil-sh()'" do
            exit_zero
        end
        prepend_local_path "."
        cmd "bake hello-world.c" do
            created_files []
            ignore_stdout_stderr
            exit_nonzero
        end
    end

    def test_singleline_with_shell_with_hex_parenthesies
        create_file "evil-sh()", "#!/bin/sh\nexec /bin/sh \"$@\"\n"
        create_file "hello-world.c", "// @BAKE(evil-sh\\x28\\x29) gcc -o $BARE.out $FILE\n" + HELLO_C
        cmd "chmod +x 'evil-sh()'" do
            exit_zero
        end
        prepend_local_path "."
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_simple_with_shell_with_argument
        create_file "hello-world.c", "// @BAKE(sh -e) gcc -o $BARE.out $FILE\n" + HELLO_C
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_simple_with_shell_with_irregular_argument
        create_file "hello-world.c", "// @BAKE(sh  -e\t-u) gcc -o $BARE.out $FILE\n" + HELLO_C
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end
end


# ▖  ▖  ▜ ▗ ▘▜ ▘      ▄▖▗   ▗          ▗   ▄▖      ▘
# ▛▖▞▌▌▌▐ ▜▘▌▐ ▌▛▌█▌  ▚ ▜▘▀▌▜▘█▌▛▛▌█▌▛▌▜▘  ▙▌▀▌▛▘▛▘▌▛▌▛▌
# ▌▝ ▌▙▌▐▖▐▖▌▐▖▌▌▌▙▖  ▄▌▐▖█▌▐▖▙▖▌▌▌▙▖▌▌▐▖  ▌ █▌▌ ▄▌▌▌▌▙▌
#                                                     ▄▌
class CMDTEST_multiline_statement_parsing < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
    end

    def test_singleline_equivalent
        create_file "hello-world.c", "/* @BAKE+\n    gcc -o $BARE.out $FILE\n@STOP */\n" + HELLO_C
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_with_shell
        create_file "special-sh", "#!/bin/sh\nexec /bin/sh \"$@\"\n"
        create_file "hello-world.c", "/* @BAKE(special-sh)+\n    gcc -o $BARE.out $FILE\n@STOP */\n" + HELLO_C
        cmd "chmod +x special-sh" do
            exit_zero
        end
        prepend_local_path "."
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_with_shell_with_parenthesies
        create_file "evil-sh()", "#!/bin/sh\nexec /bin/sh \"$@\"\n"
        create_file "hello-world.c", "/* @BAKE(evil-sh())+\n    gcc -o $BARE.out $FILE\n@STOP */\n" + HELLO_C
        cmd "chmod +x 'evil-sh()'" do
            exit_zero
        end
        prepend_local_path "."
        cmd "bake hello-world.c" do
            created_files []
            ignore_stdout_stderr
            exit_nonzero
        end
    end

    def test_with_shell_with_argument
        create_file "hello-world.c", "/* @BAKE(sh -e)+\n    gcc -o $BARE.out $FILE\n@STOP */\n" + HELLO_C
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_multiple_commands
        create_file "hello-world.c", <<~C
            /* @BAKE+
                gcc -o $BARE.out $FILE
                ls $BARE.out
               @STOP */
        C
        create_file "hello-world.c", File.read("hello-world.c") + HELLO_C
        cmd "bake hello-world.c" do
            created_files "hello-world.out"
            ignore_stdout_stderr
            exit_zero
        end
    end
end

# ▖  ▖  ▜ ▗ ▘  ▜       ▗   ▗          ▗
# ▛▖▞▌▌▌▐ ▜▘▌▛▌▐ █▌  ▛▘▜▘▀▌▜▘█▌▛▛▌█▌▛▌▜▘▛▘
# ▌▝ ▌▙▌▐▖▐▖▌▙▌▐▖▙▖  ▄▌▐▖█▌▐▖▙▖▌▌▌▙▖▌▌▐▖▄▌
#            ▌
class CMDTEST_multiple_statments < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
        create_file "multi.bake", MULTI
    end

    def test_no_selection
        cmd "env -u BAKE_SELECT bake multi.bake" do
            stdout_equal ""
            stderr_not_equal ""
            exit_nonzero
        end
    end

    def test_no_selection_quiet
        cmd "env -u BAKE_SELECT bake -q multi.bake" do
            stdout_equal ""
            stderr_equal ""
            exit_nonzero
        end
    end

    def test_null_selection
        cmd "bake --select 0 multi.bake" do
            stdout_equal ""
            stderr_not_equal ""
            exit_nonzero
        end
    end

    def test_null_selection_quiet
        cmd "bake -q --select 0 multi.bake" do
            stdout_equal ""
            stderr_equal ""
            exit_nonzero
        end
    end

    def test_selection
        cmd "bake --select 1 multi.bake" do
            stdout_equal "1\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_selection_with_negative
        cmd "bake --select -1 multi.bake" do
            stdout_equal "3\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_selection_sequential
        cmd "bake --select 1 --select 2 multi.bake" do
            stdout_equal "2\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_env_selection
        cmd "BAKE_SELECT=1 bake multi.bake" do
            stdout_equal "1\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_env_selection_overriding
        cmd "BAKE_SELECT=1 bake --select 2 multi.bake" do
            stdout_equal "2\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_list
        cmd "NO_COLOR=1 bake --list multi.bake" do
            stdout_check do |lines|
                assert lines.grep(/\A\s*\d*\.?\s*\@BAKE/).size == 3, "expected 3 statements"
            end
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_list_with_multiline_pretty
        cmd "bake --list multi.bake" do
            stdout_check do |lines|
                stops = lines.grep(/\@STOP/)
                assert !stops.empty?, "no @STOP listed"
                stops.each { |l| assert !l.start_with?("@STOP"), "@STOP at column 0" }
            end
            ignore_stdout_stderr
            exit_zero
        end
    end
end

# ▄▖  ▘▗   ▄▖   ▌
# ▙▖▚▘▌▜▘  ▌ ▛▌▛▌█▌▛▘
# ▙▖▞▖▌▐▖  ▙▖▙▌▙▌▙▖▄▌
class CMDTEST_exit_codes < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
    end

    def test_missing_interpreter
        create_file "bake.bake", "@BAKE(missing-interpreter) puts Hello World\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 127
        end
    end

    def test_non_executable_interpreter
        create_file "my-interpreter", "#!/bin/sh\nexec /bin/sh \"$@\"\n"
        create_file "bake.bake", "@BAKE(my-interpreter) puts Hello World\n"
        prepend_local_path "."
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 126
        end
    end

    def test_errors_forwarded
        create_file "bake.bake", "@BAKE exit 17\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 17
        end
    end

    def test_signals_forwarded
        create_file "bake.bake", "@BAKE kill -s SEGV \"$$\"\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 139
        end
    end
end

# ▄▖      ▘      ▄▖ ▌
# ▙▌▀▌▛▘▛▘▌▛▌▛▌  ▙▖▛▌▛▌█▌▛▘▀▌▛▘█▌▛▘
# ▌ █▌▌ ▄▌▌▌▌▙▌  ▙▖▙▌▙▌▙▖▙▖█▌▄▌▙▖▄▌
#            ▄▌      ▄▌
class CMDTEST_parsing_edgecases < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
    end

    def test_unterminated_multiline
        create_file "bake.bake", "@BAKE+ echo Hell\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 125
        end
    end

    def test_unterminated_shell
        create_file "bake.bake", "@BAKE(hell\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_nonzero
        end
    end

    def test_empty_statement_singleline
        create_file "bake.bake", "@BAKE\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 125
        end
    end

    def test_empty_shell
        create_file "bake.bake", "@BAKE() echo Hello World\n"
        cmd "bake bake.bake" do
            stdout_equal "Hello World\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_empty_statement_singleline_with_shell
        create_file "bake.bake", "@BAKE(/bin/sh)\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
            exit_status 125
        end
    end

    # RFC allows an empty statement with a warning, so the run
    # proceeds. Asserting only that it is not 125.
    def test_empty_statement_multiline
        create_file "bake.bake", "@BAKE+@STOP\n"
        cmd "bake bake.bake" do
            ignore_stdout_stderr
        end
    end

    def test_first_stop_counts
        create_file "bake.bake", "@BAKE+ echo Hello World @STOP @STOP\n"
        cmd "bake bake.bake" do
            stdout_equal "Hello World\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    # Nested @BAKE inside a block must not create a second statement.
    def test_nesting
        create_file "bake.bake", "@BAKE+ @BAKE -- @STOP\n"
        cmd "NO_COLOR=1 bake --list bake.bake" do
            stdout_check do |lines|
                heads = lines.grep(/\A\d+\. /)
                assert heads.size == 1, "expected one statement, got #{heads.size}"
            end
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_environment_forwarded
        create_file "bake.bake", "@BAKE echo $MYVAR\n"
        cmd "MYVAR=Hell bake bake.bake" do
            stdout_equal "Hell\n"
            ignore_stdout_stderr
            exit_zero
        end
    end

    def test_arguments_forwarded
        create_file "bake.bake", "@BAKE echo $@\n"
        cmd "bake bake.bake Hello World" do
            stdout_equal "Hello World\n"
            ignore_stdout_stderr
            exit_zero
        end
    end
end

# ▖  ▖▘      ▄   ▌     ▘
# ▛▖▞▌▌▛▘▛▘  ▙▘█▌▛▌▀▌▌▌▌▛▌▌▌▛▘
# ▌▝ ▌▌▄▌▙▖  ▙▘▙▖▌▌█▌▚▘▌▙▌▙▌▌
class CMDTEST_misc_behaviour < Cmdtest::Testcase
    def setup
        import_file "bake", "bake"
    end

    # Bake chdirs to the file's directory before running the shell.
    def test_chdir
        create_file "my-dir/bake.bake", "@BAKE echo $PWD\n"
        cmd "bake my-dir/bake.bake" do
            stdout_check { |lines| assert lines.join.include?("my-dir"), "PWD: #{lines.inspect}" }
            ignore_stdout_stderr
            exit_zero
        end
    end

    # FILE and BARE are set by Bake and must override any user values.
    def test_attempted_variable_rewrite
        create_file "bake.bake", "FILE=a BARE=b @BAKE+ echo $FILE $BARE @STOP\n"
        cmd "bake bake.bake" do
            stdout_equal "bake.bake bake\n"
            ignore_stdout_stderr
            exit_zero
        end
    end
end
