# 5. The shell: the language of Linux

The shell (bash is the usual one) is a program that reads what you type, runs programs, and connects them. It is the "language" of Linux: commands are words, options are adjectives (`-l`, `--all`), files are the objects.

Core commands: `ls` list, `cd` move, `pwd` where am I, `cp` `mv` `rm` copy/move/delete, `mkdir`, `cat` show a file, `less` page through it, `grep` search text, `find` search for files, `sort`, `uniq`, `wc` count, `head`/`tail`, `man NAME` the manual page.

Pipes and redirection are the main idea: `command1 | command2` sends the output of one into the next. `>` writes output to a file, `>>` appends, `<` reads from a file. Example: `ps aux | grep firefox | wc -l` counts firefox processes. Small tools combined like building blocks is the Unix philosophy in practice.

Variables and scripts: a text file of commands starting with `#!/bin/bash` is a program. It has variables (`name=Jarvis; echo $name`), if/then, loops and functions. Exit codes: 0 means success, anything else means failure; `&&` runs the next command only if the last succeeded.

Wildcards: `*.txt` means all files ending in .txt. Quotes matter: spaces in file names must be quoted. Tab completes names, the up arrow repeats history.

Strengths: repeatable, scriptable, fast, works over a remote connection. Weaknesses: terse names and inconsistent options, easy to make a destructive typo, quoting rules confuse beginners.
