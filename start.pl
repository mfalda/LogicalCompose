/*  Starts LogicalCompose as a program:

        swipl-win -Depilog=false start.pl [project.lcp]

    With -Depilog=false only the program window opens. Without it, the Prolog
    console opens too: useful to see errors, and to be closed separately.
*/
:- use_module(library(pce)).
:- use_module(library(broadcast)).
:- use_module(src/logicalcompose).

:- initialization(start, main).

start :-
    thread_self(Me),
    listen(start, lc(closed), thread_send_message(Me, closed)),
    current_prolog_flag(argv, Argv),
    (   Argv = [File|_]
    ->  logicalcompose(File)
    ;   logicalcompose
    ),
    wait(Me).

%   The graphics thread must dispatch events; any other thread can just wait.
wait(main) :-
    !,
    repeat,
    ignore(send(@display, dispatch)),
    thread_peek_message(closed),
    !.
wait(_) :-
    thread_get_message(closed).
