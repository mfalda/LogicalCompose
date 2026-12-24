/*  LogicalCompose: logical core. It depends on neither XPCE nor LaTeX.

    A document is doc(Nodes, Edges):
      Nodes = list of node(Id, Kind, Title, Text, X, Y)
              Kind: section | subsection | text; Y grows downwards
      Edges = ordered set of A-B, meaning "A comes before B"

    Invariant: read from top to bottom (left to right at equal height), the
    nodes always respect all the edges. The visual order is therefore already
    a topological order, and it is the same as the text order.

    No library(yall) lambdas: if the library is already loaded, as with the
    swipl-win console, outer variables not declared with {X}/ are not shared,
    and the same code gives a different result.
*/
:- module(lc_model,
          [ empty_doc/1,            % -Doc
            add_node/6,             % +Doc0, +Kind, +Title, +X-Y, -Doc, -Id
            update_node/6,          % +Doc0, +Id, +Kind, +Title, +Text, -Doc
            delete_node/3,          % +Doc0, +Id, -Doc
            move_node/4,            % +Doc0, +Id, +X-Y, -Result
            move_in_order/4,        % +Doc0, +Id, +Before, -Result
            block/3,                % +Doc, +Id, -Ids
            arrange/3,              % +Doc0, +Positions, -Doc
            add_edge/3,             % +Doc0, +A-B, -Result
            delete_edge/3,          % +Doc0, +A-B, -Doc
            doc_order/2,            % +Doc, -Ids
            doc_node/3,             % +Doc, ?Id, -Node
            valid_doc/1,            % @Doc
            save_doc/2,             % +File, +Doc
            save_doc/3,             % +File, +Doc, +Bib
            load_doc/2,             % +File, -Doc
            load_doc/3              % +File, -Doc, -Bib
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(ordsets)).
:- use_module(library(ugraphs)).
:- use_module(library(readutil)).
:- use_module(library(error)).

empty_doc(doc([], [])).

doc_node(doc(Ns, _), Id, node(Id, K, T, X, Px, Py)) :-
    member(node(Id, K, T, X, Px, Py), Ns).

add_node(doc(Ns, Es), Kind, Title, X-Y, doc([N|Ns], Es), Id) :-
    findall(I, member(node(I,_,_,_,_,_), Ns), Is),
    max_list([0|Is], Max),
    Id is Max+1,
    N = node(Id, Kind, Title, "", X, Y).

update_node(doc(Ns0, Es), Id, Kind, Title, Text, doc(Ns, Es)) :-
    selectchk(node(Id, _, _, _, X, Y), Ns0, node(Id, Kind, Title, Text, X, Y), Ns).

delete_node(doc(Ns0, Es0), Id, doc(Ns, Es)) :-
    selectchk(node(Id,_,_,_,_,_), Ns0, Ns),
    exclude(touches(Id), Es0, Es).

touches(Id, Id-_) :- !.
touches(Id, _-Id).

delete_edge(doc(Ns, Es0), E, doc(Ns, Es)) :-
    ord_subtract(Es0, [E], Es).

%!  move_node(+Doc0, +Id, +Pos, -Result)
%
%   Result = ok(Doc), or constraint(A-B) if the move would put B above A.
%   Checking the direct edges is enough: if they all hold, the indirect
%   precedences hold too.

move_node(doc(Ns0, Es), Id, X-Y, Result) :-
    selectchk(node(Id, K, T, S, _, _), Ns0, node(Id, K, T, S, X, Y), Ns),
    Doc = doc(Ns, Es),
    (   violated(Doc, E)
    ->  Result = constraint(E)
    ;   Result = ok(Doc)
    ).

%!  block(+Doc, +Id, -Ids)
%   Ids that move together with Id in the text: a section takes along
%   everything up to the next section, a subsection takes its texts.

block(Doc, Id, [Id|Block]) :-
    doc_order(Doc, Order),
    append(_, [Id|After], Order),
    !,
    kind(Doc, Id, Kind),
    under(After, Kind, Doc, Block).

under([I|Is], Kind, Doc, [I|Block]) :-
    kind(Doc, I, K),
    inside(K, Kind),
    !,
    under(Is, Kind, Doc, Block).
under(_, _, _, []).

inside(text, section).
inside(text, subsection).
inside(subsection, section).

kind(Doc, Id, Kind) :-
    doc_node(Doc, Id, node(_, Kind, _, _, _, _)),
    !.

%!  move_in_order(+Doc0, +Id, +Before, -Result)
%
%   Move the block of Id in the text, to just before node Before or to the
%   `end`. Result is as in move_node/4. In the graph only the heights
%   change: the block goes below the node that precedes it and, if there is
%   no room, all the following nodes move down by the same amount.

move_in_order(Doc, Id, Before, Result) :-
    Doc = doc(Ns, Es),
    doc_order(Doc, Order),
    block(Doc, Id, Block),
    subtract(Order, Block, Rest),
    (   Before == end
    ->  Pre = Rest, Post = []
    ;   memberchk(Before, Block)
    ->  append(Pre, [Id|_], Order), subtract(Rest, Pre, Post)
    ;   append(Pre, [Before|Post0], Rest), Post = [Before|Post0]
    ),
    !,
    append([Pre, Block, Post], New),
    (   New == Order
    ->  Result = ok(Doc)
    ;   member(A-B, Es),
        nth1(IA, New, A), nth1(IB, New, B), IA > IB
    ->  Result = constraint(A-B)
    ;   y(Ns, Id, Y0),
        last(Block, Last), y(Ns, Last, Y1),
        (   last(Pre, Prev) -> y(Ns, Prev, YP), Start is YP+70
        ;   Order = [First|_], y(Ns, First, Start)
        ),
        End is Start+Y1-Y0,
        shift(Block, Start-Y0, Ns, Ns1),
        (   Post = [Next|_], y(Ns, Next, YN), YN < End+70
        ->  shift(Post, End+70-YN, Ns1, Ns2)
        ;   Ns2 = Ns1
        ),
        Result = ok(doc(Ns2, Es))
    ).

y(Ns, Id, Y) :- memberchk(node(Id,_,_,_,_,Y), Ns).

shift(Ids, Delta, Ns0, Ns) :-
    maplist(shift_node(Ids, Delta), Ns0, Ns).

shift_node(Ids, Delta, node(I,K,T,S,X,Y0), node(I,K,T,S,X,Y)) :-
    (   memberchk(I, Ids) -> Y is Y0+Delta ; Y = Y0 ).

%!  arrange(+Doc0, +Positions, -Doc) is semidet.
%
%   Give every node the position in Positions, a list of Id-(X-Y). Fails
%   if the text order would change.

arrange(doc(Ns0, Es), Positions, Doc) :-
    maplist(place(Positions), Ns0, Ns),
    Doc = doc(Ns, Es),
    \+ violated(Doc, _),
    doc_order(doc(Ns0, Es), Order),
    doc_order(Doc, Order).

place(Positions, node(I,K,T,S,_,_), node(I,K,T,S,X,Y)) :-
    memberchk(I-(X-Y), Positions).

%!  add_edge(+Doc0, +Edge, -Result)
%
%   Result = ok(Doc), exists, or cycle(Ids) with the path B..A that is
%   already there. If B was above A, the nodes are redistributed over the
%   positions already in use, so as to restore the invariant.

add_edge(doc(Ns, Es), A-B, Result) :-
    (   ord_memberchk(A-B, Es)
    ->  Result = exists
    ;   ord_add_element(Es, A-B, Es1),
        Doc1 = doc(Ns, Es1),
        graph(Doc1, G),
        (   top_sort(G, _)
        ->  restore_invariant(Doc1, Doc),
            Result = ok(Doc)
        ;   path(G, B, A, Path),
            Result = cycle(Path)
        )
    ).

graph(doc(Ns, Es), G) :-
    findall(I, member(node(I,_,_,_,_,_), Ns), Is),
    vertices_edges_to_ugraph(Is, Es, G).

% library(ugraphs) tells whether B is reachable, but not by which route:
% the path only serves to show the user which cycle would be created.
path(G, From, To, Path) :-
    path(From, To, G, [From], Path),
    !.
path(To, To, _, _, [To]).
path(N, To, G, Seen, [N|Path]) :-
    neighbours(N, G, Ms),
    member(M, Ms),
    \+ memberchk(M, Seen),
    reachable(M, G, R),
    memberchk(To, R),
    path(M, To, G, [M|Seen], Path).

%!  violated(+Doc, -Edge) is semidet.
violated(doc(Ns, Es), A-B) :-
    member(A-B, Es),
    memberchk(node(A,_,_,_,XA,YA), Ns),
    memberchk(node(B,_,_,_,XB,YB), Ns),
    pos(YA,XA,A) @> pos(YB,XB,B),
    !.

by_position(Ns, Sorted) :-
    map_list_to_pairs(node_pos, Ns, Ps),
    keysort(Ps, Ss),
    pairs_values(Ss, Sorted).

node_pos(node(I,_,_,_,X,Y), pos(Y,X,I)).

%!  doc_order(+Doc, -Ids)
%
%   Text order. top_sort/2 returns any valid order; here we need the one
%   that follows the positions: each step takes the highest node among those
%   with no predecessors still to be written.

doc_order(doc(Ns, Es), Ids) :-
    by_position(Ns, Sorted),
    findall(I, member(node(I,_,_,_,_,_), Sorted), Is),
    greedy(Is, Es, Ids0),
    Ids = Ids0.                 % afterwards: greedy/3 would accept any valid order

greedy([], _, []).
greedy([I0|Is0], Es, [I|Order]) :-
    Is = [I0|Is0],
    member(I, Is),
    \+ member(_-I, Es),
    !,
    selectchk(I, Is, Is1),
    exclude(starts_at(I), Es, Es1),
    greedy(Is1, Es1, Order).

starts_at(I, I-_).

restore_invariant(Doc, Doc) :-
    \+ violated(Doc, _),
    !.
restore_invariant(doc(Ns, Es), doc(Ns1, Es)) :-
    doc_order(doc(Ns, Es), Ids),
    by_position(Ns, Slots),
    maplist(fill_slot(Ns), Ids, Slots, Ns1).

fill_slot(Ns, Id, node(_,_,_,_,X,Y), node(Id,K,T,S,X,Y)) :-
    memberchk(node(Id,K,T,S,_,_), Ns).

%!  valid_doc(@Doc) is semidet.
valid_doc(Doc) :-
    ground(Doc),
    Doc = doc(Ns, Es),
    is_list(Ns), is_list(Es),
    maplist(valid_node, Ns),
    findall(I, member(node(I,_,_,_,_,_), Ns), Is),
    is_set(Is),
    sort(Es, Es),
    forall(member(E, Es),
           ( E = A-B, A \== B, memberchk(A, Is), memberchk(B, Is) )),
    graph(Doc, G),
    top_sort(G, _),
    \+ violated(Doc, _).

valid_node(node(I, K, T, S, X, Y)) :-
    integer(I), I > 0,
    memberchk(K, [section, subsection, text]),
    string(T), string(S), integer(X), integer(Y).

%!  save_doc(+File, +Doc)
%!  save_doc(+File, +Doc, +Bib)
%   Writes a temporary file first: if something goes wrong halfway, the
%   previous save stays intact. Bib, the path of the .bib file or none, is a
%   second term, which earlier versions of the program ignore.

save_doc(File, Doc) :-
    save_doc(File, Doc, none).

save_doc(File, Doc, Bib) :-
    must_be(ground, Doc),
    atom_concat(File, '.tmp', Tmp),
    setup_call_cleanup(
        open(Tmp, write, Out, [encoding(utf8)]),
        ( format(Out, '% LogicalCompose 2~n', []),
          write_term(Out, Doc, [quoted(true), fullstop(true), nl(true)]),
          (   Bib == none
          ->  true
          ;   write_term(Out, bibliography(Bib),
                         [quoted(true), fullstop(true), nl(true)])
          )
        ),
        close(Out)),
    rename_file(Tmp, File).

%!  load_doc(+File, -Doc)
%!  load_doc(+File, -Doc, -Bib)
%   Also reads version 1 files, which used Italian names for the kinds.

load_doc(File, Doc) :-
    load_doc(File, Doc, _).

load_doc(File, Doc, Bib) :-
    setup_call_cleanup(
        open(File, read, In, [encoding(utf8)]),
        ( read_term(In, Doc0, []), read_term(In, Bib0, []) ),
        close(In)),
    (   ground(Doc0),
        upgrade(Doc0, Doc),
        valid_doc(Doc)
    ->  (   Bib0 = bibliography(Bib1), atom(Bib1) -> Bib = Bib1 ; Bib = none )
    ;   domain_error(logicalcompose_file, File)
    ).

upgrade(doc(Ns0, Es), doc(Ns, Es)) :-
    is_list(Ns0),
    maplist(upgrade_node, Ns0, Ns).

upgrade_node(node(I,K0,T,S,X,Y), node(I,K,T,S,X,Y)) :-
    (   version_1_kind(K0, K1) -> K = K1 ; K = K0 ).

version_1_kind(sezione,      section).
version_1_kind(sottosezione, subsection).
version_1_kind(testo,        text).
