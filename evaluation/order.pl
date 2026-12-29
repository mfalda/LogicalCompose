/*  LogicalCompose: evaluation of the order, as reported in example-article.lcp.
    The results are in order-results.txt.

    Random articles are changed by random actions: moves in the graph and in
    the text, arrows added and removed, ideas added and removed. After each
    action the order of the text is checked against all the solid arrows, and
    each refusal is checked too: would the action really have broken the order? The
    order of the text must also be that of the heights in the graph.
    The checks below share no code with lc_model. Then the time of an action is
    measured on articles of growing size, without the window.

    Run it from this folder, in about half a minute:   swipl order.pl
*/
:- use_module('../src/lc_model').
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(aggregate)).
:- use_module(library(assoc)).
:- use_module(library(random)).

:- initialization(main, main).

:- dynamic count/2.

seed(2026).
articles(200).
actions(200).
ideas(40).

main :-
    seed(Seed), set_random(seed(Seed)),
    articles(N), actions(M), ideas(Size),
    current_prolog_flag(version_data, swi(V1, V2, V3, _)),
    format("SWI-Prolog ~w.~w.~w, seed ~w: ~w articles of ~w ideas, ~w actions each~n", [V1, V2, V3, Seed, N, Size, M]),
    forall(between(1, N, _), one_article(Size, M)),
    findall(K-C, count(K, C), Pairs0),
    sort(Pairs0, Pairs),
    forall(member(K-C, Pairs), format("~w: ~D~n", [K, C])),
    forall(member(S, [50, 100, 200, 400]), timing(S)).

add(Key) :-
    (   retract(count(Key, C0)) -> true ; C0 = 0 ),
    C is C0+1,
    assertz(count(Key, C)).

one_article(Size, M) :-
    random_article(Size, Size, Doc),
    must_be_true(broken(Doc, [])),
    numlist(1, M, Is),
    foldl(one_action, Is, Doc, _).

must_be_true(Goal) :-
    (   call(Goal) -> true ; throw(error(evaluation_failed(Goal), _)) ).


                /*******************************
                *           ACTIONS            *
                *******************************/

one_action(_, Doc0, Doc) :-
    random_between(1, 100, R),
    (   R =< 35 -> move_in_graph(Doc0, Doc)
    ;   R =< 70 -> move_in_text(Doc0, Doc)
    ;   R =< 85 -> new_arrow(Doc0, Doc)
    ;   R =< 95 -> remove_arrow(Doc0, Doc)
    ;   other_idea(Doc0, Doc)
    ),
    add(actions),
    broken(Doc, Bs),
    (   Bs == [] -> true ; add('ORDER BROKEN') ),
    Doc = doc(Ns, _, _),
    doc_order(Doc, Order),
    (   by_height(Ns, Order) -> true ; add('GRAPH AND TEXT DIFFER') ).

%   One node alone, to a random place

move_in_graph(Doc0, Doc) :-
    Doc0 = doc(Ns0, As, Ls),
    random_member(node(Id, K, T, S, X, Y0), Ns0),
    aggregate_all(max(Y), member(node(_, _, _, _, _, Y), Ns0), Max),
    random_between(0, Max, Y1),
    move_node(Doc0, Id, X-Y1, Result),
    selectchk(node(Id, K, T, S, X, Y0), Ns0, node(Id, K, T, S, X, Y1), Ns),
    by_height(Ns, Free),
    result(move_in_graph, Result, Free, doc(Ns0, As, Ls), Doc).

%   An idea, with those under it if it is a heading, to a random place

move_in_text(Doc0, Doc) :-
    Doc0 = doc(Ns, _, _),
    random_member(node(Id, _, _, _, _, _), Ns),
    doc_order(Doc0, Order),
    block(Doc0, Id, Block),
    subtract(Order, Block, Rest),
    random_member(Before, [end|Rest]),
    move_in_order(Doc0, Id, Before, Result),
    (   Before == end
    ->  append(Rest, Block, Free)
    ;   append(Pre, [Before|Post], Rest)
    ->  append([Pre, Block, [Before|Post]], Free)
    ),
    result(move_in_text, Result, Free, Doc0, Doc).

%   Free is the order that the text would have if there were no rule

result(What, Result, Free, Doc0, Doc) :-
    solid(Doc0, Es),
    backwards(Free, Es, Bs),
    add(What),
    (   Result = ok(Doc)
    ->  ( Bs == [] -> true ; add(What/'WRONGLY ALLOWED') ),
        (   doc_order(Doc, Free) -> true ; add(What/'ANOTHER ORDER') )
    ;   Result = constraint(_)
    ->  Doc = Doc0,
        add(What/refused),
        ( Bs == [] -> add(What/'WRONGLY REFUSED') ; true )
    ).

new_arrow(Doc0, Doc) :-
    Doc0 = doc(Ns, _, _),
    random_member(node(A, _, _, _, _, _), Ns),
    random_member(node(B, _, _, _, _, _), Ns),
    (   A == B
    ->  Doc = Doc0
    ;   add_arrow(Doc0, arrow(A, B, solid, ""), Result),
        solid(Doc0, Es),
        ( reaches([B], [], Es, A) -> Cycle = true ; Cycle = false ),
        add(new_arrow),
        (   Result = ok(Doc)
        ->  ( Cycle == true -> add(new_arrow/'WRONGLY ALLOWED') ; true )
        ;   Doc = Doc0,
            (   Result = cycle(_)
            ->  add(new_arrow/refused),
                ( Cycle == false -> add(new_arrow/'WRONGLY REFUSED') ; true )
            ;   add(new_arrow/exists)
            )
        )
    ).

remove_arrow(Doc0, Doc) :-
    solid(Doc0, Es),
    (   Es == []
    ->  Doc = Doc0
    ;   random_member(E, Es),
        delete_arrow(Doc0, E, solid, Doc),
        add(remove_arrow)
    ).

%   One idea goes and another one comes, so the size stays the same

other_idea(Doc0, Doc) :-
    Doc0 = doc(Ns, _, _),
    random_member(node(Id, _, _, _, _, _), Ns),
    delete_node(Doc0, Id, Doc1),
    aggregate_all(max(Y), member(node(_, _, _, _, _, Y), Ns), Max),
    random_between(0, Max, Y1),
    add_node(Doc1, text, "New", 100-Y1, Doc, _),
    add(other_idea).


                /*******************************
                *            CHECKS            *
                *******************************/

solid(doc(_, As, _), Es) :-
    findall(A-B, member(arrow(A, B, solid, _), As), Es).

%   The solid arrows that go backwards in the text

broken(Doc, Bs) :-
    doc_order(Doc, Order),
    Doc = doc(Ns, _, _),
    length(Ns, N),
    must_be_true(length(Order, N)),
    solid(Doc, Es),
    backwards(Order, Es, Bs).

backwards(Order, Es, Bs) :-
    findall(Id-I, nth1(I, Order, Id), Pairs),
    list_to_assoc(Pairs, Place),
    findall(A-B, ( member(A-B, Es), get_assoc(A, Place, I), get_assoc(B, Place, J), I >= J ), Bs).

by_height(Ns, Ids) :-
    findall(p(Y, X, Id), member(node(Id, _, _, _, X, Y), Ns), Ps0),
    msort(Ps0, Ps),
    findall(Id, member(p(_, _, Id), Ps), Ids).

reaches([A|_], _, _, A) :- !.
reaches([I|Is], Seen, Es, A) :-
    (   memberchk(I, Seen)
    ->  reaches(Is, Seen, Es, A)
    ;   findall(J, member(I-J, Es), Js),
        append(Js, Is, Next),
        reaches(Next, [I|Seen], Es, A)
    ).


                /*******************************
                *       RANDOM ARTICLES        *
                *******************************/

%   Size ideas, of which one in eight is a section and one in eight a
%   sub-section, and NA solid arrows between random pairs, all downwards

random_article(Size, NA, doc(Ns, As, [])) :-
    findall(node(I, K, "Title", "Text.", X, Y),
            ( between(1, Size, I), random_kind(I, K), random_between(0, 600, X), Y is I*70 ), Ns),
    random_arrows(NA, Size, [], As).

random_kind(1, section) :- !.
random_kind(_, K) :-
    random_between(1, 8, R),
    (   R =:= 1 -> K = section ; R =:= 2 -> K = subsection ; K = text ).

random_arrows(0, _, As, As) :- !.
random_arrows(N, Size, As0, As) :-
    random_between(1, Size, I), random_between(1, Size, J),
    (   I < J, \+ memberchk(arrow(I, J, solid, _), As0)
    ->  sort([arrow(I, J, solid, "")|As0], As1), N1 is N-1
    ;   As1 = As0, N1 = N
    ),
    random_arrows(N1, Size, As1, As).


                /*******************************
                *             TIME             *
                *******************************/

%   Moves in the text, which also have to find the block and the new heights

timing(Size) :-
    findall(T, ( between(1, 100, _), random_article(Size, Size, Doc), one_move(Doc, T) ), Ts),
    msort(Ts, Sorted),
    nth1(50, Sorted, Median), nth1(95, Sorted, P95),
    format("~w ideas: a move takes ~2f ms (median), ~2f ms (95th percentile)~n", [Size, Median, P95]).

one_move(Doc, T) :-
    Doc = doc(Ns, _, _),
    random_member(node(Id, _, _, _, _, _), Ns),
    get_time(T0),
    doc_order(Doc, Order), block(Doc, Id, Block), subtract(Order, Block, Rest),
    random_member(Before, [end|Rest]),
    move_in_order(Doc, Id, Before, Result),
    ( Result = ok(New) -> doc_order(New, _) ; true ),
    get_time(T1),
    T is (T1-T0)*1000.
