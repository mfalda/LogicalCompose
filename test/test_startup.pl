/*  Test of the real startup: opens the given project, checks graph and boxes,
    closes the window and writes the result to a file.

        swipl-win [-Depilog=false] test/test_startup.pl project.lcp result.txt
*/
:- use_module(library(pce)).
:- use_module('../src/lc_session').
:- ['../start'].

:- initialization(check, main).

check :-
    current_prolog_flag(argv, [_, Out]),
    new(T, timer(2)),       % repeating: with `once` it did not fire on example-article.lcp
    send(T, message, message(@prolog, check_window, T, Out)),
    send(T, start),
    start,
    report(Out, closed).

%   The window closes also when the check fails or raises an error.
check_window(T, Out) :-
    get(@display_manager?frames, find,
        message(@arg1, instance_of, lc_frame), F),
    send(T, stop),
    (   catch(compare_window(F, Out), E, true)
    ->  ( var(E) -> true ; report(Out, error(E)) )
    ;   report(Out, failed)
    ),
    send(F, quit).

compare_window(F, Out) :-
    session_doc(doc(Ns, Es, _)),
    length(Ns, N), length(Es, E),
    get(F, member, canvas, C),
    get(C?graph?graphicals, find_all, message(@arg1, instance_of, lc_node), Drawn),
    get(Drawn, size, G),
    findall(A-B, ( member(arrow(A, B, Style, _), Es), get(C, arrow, A, B, Style, _) ), As),
    length(As, GA),
    get(F, member, texts, P), get(P, boxes, Boxes), length(Boxes, BN),
    (   N > 0, G =:= N, GA =:= E, BN =:= N -> R = ok ; R = failed ),
    report(Out, R-[nodes=N, arrows=E, nodes_drawn=G, arrows_drawn=GA, boxes=BN]).

report(Out, T) :-
    setup_call_cleanup(open(Out, append, S), format(S, '~q~n', [T]), close(S)).
