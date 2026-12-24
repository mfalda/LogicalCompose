/*  Test of the real startup: opens the given project, checks graph and boxes,
    closes the window and writes the result to a file.

        swipl-win [-Depilog=false] test_startup.pl project.lcp result.txt
*/
:- use_module(library(pce)).
:- use_module(lc_session).
:- [start].

:- initialization(check, main).

check :-
    current_prolog_flag(argv, [_, Out]),
    new(T, timer(2, message(@prolog, check_window, Out))),
    send(T, start, once),
    start,
    report(Out, closed).

check_window(Out) :-
    session_doc(doc(Ns, Es)),
    length(Ns, N), length(Es, E),
    get(@display_manager?frames, find,
        message(@arg1, instance_of, lc_frame), F),
    get(F, member, canvas, C), get(C?graphicals, size, G),
    get(F, member, texts, P),  get(P?graphicals, size, B),
    (   N > 0, G =:= N+E, B =:= N -> R = ok ; R = failed ),
    report(Out, R-[nodes=N, arrows=E, in_graph=G, boxes=B]),
    send(F, quit).

report(Out, T) :-
    setup_call_cleanup(open(Out, append, S), format(S, '~q~n', [T]), close(S)).
