/*  LogicalCompose: logical core. It depends on neither XPCE nor LaTeX.

    A document is doc(Nodes, Arrows, Labels):
      Nodes = list of node(Id, Kind, Title, Text, X, Y)
              Kind: section | subsection | text | figure | table;
              Y grows downwards
      Arrows = ordered set of arrow(A, B, Style, Label), at most one for each
              A, B and Style. Label is a string, "" if there is none.
              solid: "A comes before B"; dotted: a relation, no constraint
      Labels = ordered set of Id-Label, at most one for each node: the \label
              of a figure or a table, a string. A node that was one before
              may keep its own, in case it becomes one again
      The solid arrows, as pairs A-B, are called edges below.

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
            doc_edges/2,            % +Doc, -Edges
            add_arrow/3,            % +Doc0, +Arrow, -Result
            change_arrow/6,         % +Doc0, +A-B, +Style0, +Style, +Label, -Result
            delete_arrow/4,         % +Doc0, +A-B, +Style, -Doc
            doc_order/2,            % +Doc, -Ids
            doc_node/3,             % +Doc, ?Id, -Node
            doc_label/3,            % +Doc, ?Id, -Label
            set_label/4,            % +Doc0, +Id, +Label, -Doc
            float_kind/1,           % ?Kind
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

empty_doc(doc([], [], [])).

doc_node(doc(Ns, _, _), Id, node(Id, K, T, X, Px, Py)) :-
    member(node(Id, K, T, X, Px, Py), Ns).

%   A node without a label fails. Label "" removes it.

doc_label(doc(_, _, Ls), Id, Label) :-
    member(Id-Label, Ls).

set_label(doc(Ns, As, Ls0), Id, Label, doc(Ns, As, Ls)) :-
    exclude(label_of(Id), Ls0, Ls1),
    (   Label == "" -> Ls = Ls1 ; ord_add_element(Ls1, Id-Label, Ls) ).

label_of(Id, Id-_).

%   The kinds that LaTeX moves to a good place, with a caption and a number

float_kind(figure).
float_kind(table).

add_node(doc(Ns, Es, Ls), Kind, Title, X-Y, doc([N|Ns], Es, Ls), Id) :-
    findall(I, member(node(I,_,_,_,_,_), Ns), Is),
    max_list([0|Is], Max),
    Id is Max+1,
    N = node(Id, Kind, Title, "", X, Y).

update_node(doc(Ns0, Es, Ls), Id, Kind, Title, Text, doc(Ns, Es, Ls)) :-
    selectchk(node(Id, _, _, _, X, Y), Ns0, node(Id, Kind, Title, Text, X, Y), Ns).

delete_node(doc(Ns0, Es0, Ls0), Id, doc(Ns, Es, Ls)) :-
    selectchk(node(Id,_,_,_,_,_), Ns0, Ns),
    exclude(touches(Id), Es0, Es),
    exclude(label_of(Id), Ls0, Ls).

touches(Id, arrow(Id,_,_,_)) :- !.
touches(Id, arrow(_,Id,_,_)).

doc_edges(doc(_, As, _), Es) :-
    findall(A-B, member(arrow(A,B,solid,_), As), Es).

solid_arrow(A-B, arrow(A, B, solid, "")).

delete_edge(Doc0, E, Doc) :-
    delete_arrow(Doc0, E, solid, Doc).

delete_arrow(doc(Ns, As0, Ls), A-B, Style, doc(Ns, As, Ls)) :-
    exclude(is_arrow(A, B, Style), As0, As).

is_arrow(A, B, Style, arrow(A, B, Style, _)).

%!  move_node(+Doc0, +Id, +Pos, -Result)
%
%   Result = ok(Doc), or constraint(A-B) if the move would put B above A.
%   Checking the direct edges is enough: if they all hold, the indirect
%   precedences hold too.

move_node(doc(Ns0, Es, Ls), Id, X-Y, Result) :-
    selectchk(node(Id, K, T, S, _, _), Ns0, node(Id, K, T, S, X, Y), Ns),
    Doc = doc(Ns, Es, Ls),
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

inside(subsection, section).
inside(Kind, Section) :-
    memberchk(Kind, [text, figure, table]),
    memberchk(Section, [section, subsection]).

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
    Doc = doc(Ns, As, Ls),
    doc_edges(Doc, Es),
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
        Result = ok(doc(Ns2, As, Ls))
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

arrange(doc(Ns0, Es, Ls), Positions, Doc) :-
    maplist(place(Positions), Ns0, Ns),
    Doc = doc(Ns, Es, Ls),
    \+ violated(Doc, _),
    doc_order(doc(Ns0, Es, Ls), Order),
    doc_order(Doc, Order).

place(Positions, node(I,K,T,S,_,_), node(I,K,T,S,X,Y)) :-
    memberchk(I-(X-Y), Positions).

%!  add_edge(+Doc0, +Edge, -Result)
%
%   Result = ok(Doc), exists, or cycle(Ids) with the path B..A that is
%   already there. If B was above A, the nodes are redistributed over the
%   positions already in use, so as to restore the invariant.

add_edge(Doc, E, Result) :-
    solid_arrow(E, Arrow),
    add_arrow(Doc, Arrow, Result).

%!  add_arrow(+Doc0, +Arrow, -Result)
%   As add_edge/3. A dotted arrow is never refused, unless it exists.

add_arrow(doc(Ns, As, Ls), Arrow, Result) :-
    Arrow = arrow(A, B, Style, _),
    (   memberchk(arrow(A, B, Style, _), As)
    ->  Result = exists
    ;   ord_add_element(As, Arrow, As1),
        Doc1 = doc(Ns, As1, Ls),
        (   Style == dotted
        ->  Result = ok(Doc1)
        ;   graph(Doc1, G),
            (   top_sort(G, _)
            ->  restore_invariant(Doc1, Doc),
                Result = ok(Doc)
            ;   path(G, B, A, Path),
                Result = cycle(Path)
            )
        )
    ).

%!  change_arrow(+Doc0, +A-B, +Style0, +Style, +Label, -Result)
%   Give another style, another label or both to an arrow. Results as in
%   add_arrow/3: making it solid needs the same checks as a new arrow.

change_arrow(Doc0, A-B, Style0, Style, Label, Result) :-
    delete_arrow(Doc0, A-B, Style0, Doc1),
    add_arrow(Doc1, arrow(A, B, Style, Label), Result).

acyclic(Doc) :-
    graph(Doc, G),
    top_sort(G, _).

graph(Doc, G) :-
    Doc = doc(Ns, _, _),
    doc_edges(Doc, Es),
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
violated(Doc, A-B) :-
    Doc = doc(Ns, As, _),
    member(arrow(A, B, solid, _), As),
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

doc_order(Doc, Ids) :-
    Doc = doc(Ns, _, _),
    doc_edges(Doc, Es),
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
restore_invariant(doc(Ns, Es, Ls), doc(Ns1, Es, Ls)) :-
    doc_order(doc(Ns, Es, Ls), Ids),
    by_position(Ns, Slots),
    maplist(fill_slot(Ns), Ids, Slots, Ns1).

fill_slot(Ns, Id, node(_,_,_,_,X,Y), node(Id,K,T,S,X,Y)) :-
    memberchk(node(Id,K,T,S,_,_), Ns).

%!  valid_doc(@Doc) is semidet.
valid_doc(Doc) :-
    ground(Doc),
    Doc = doc(Ns, As, Ls),
    is_list(Ns), is_list(As), is_list(Ls),
    maplist(valid_node, Ns),
    findall(I, member(node(I,_,_,_,_,_), Ns), Is),
    is_set(Is),
    sort(As, As),
    forall(member(Arrow, As),
           ( Arrow = arrow(A, B, Style, Label), A \== B,
             memberchk(A, Is), memberchk(B, Is),
             memberchk(Style, [solid, dotted]), string(Label) )),
    findall(k(A, B, Style), member(arrow(A, B, Style, _), As), Keys),
    is_set(Keys),
    sort(1, @<, Ls, Ls),                    % ordered, one for each node
    forall(member(L, Ls),
           ( L = Id-Label, memberchk(Id, Is), string(Label), Label \== "" )),
    acyclic(Doc),
    \+ violated(Doc, _).

valid_node(node(I, K, T, S, X, Y)) :-
    integer(I), I > 0,
    memberchk(K, [section, subsection, text, figure, table]),
    string(T), string(S), integer(X), integer(Y).

%!  save_doc(+File, +Doc)
%!  save_doc(+File, +Doc, +Bib)
%   One fact per statement, in text order. Bib is the path of the .bib file
%   or none. Writes a temporary file first: if something goes wrong halfway,
%   the previous save stays intact.

save_doc(File, Doc) :-
    save_doc(File, Doc, none).

save_doc(File, Doc, Bib) :-
    must_be(ground, Doc),
    doc_facts(Doc, Bib, Facts),
    atom_concat(File, '.tmp', Tmp),
    setup_call_cleanup(
        open(Tmp, write, Out, [encoding(utf8)]),
        ( format(Out, '% LogicalCompose 4~n', []),
          format(Out, '% node(Id, Kind, Title), position(Id, X, Y), text(Id, LaTeX)~n', []),
          format(Out, '% label(Id, Label): the \\label of a figure or a table~n', []),
          format(Out, '% arrow(From, To, Style, Label): a solid arrow means "From comes before To"~n~n', []),
          forall(member(Fact, Facts),
                 write_term(Out, Fact, [quoted(true), spacing(next_argument),
                                        fullstop(true), nl(true)]))
        ),
        close(Out)),
    rename_file(Tmp, File).

doc_facts(Doc, Bib, Facts) :-
    Doc = doc(_, Arrows, _),
    doc_order(Doc, Ids),
    findall(F, ( member(Id, Ids),
                 (   doc_node(Doc, Id, N), node_fact(N, F)
                 ;   doc_label(Doc, Id, L), F = label(Id, L)
                 ) ), Fs),
    (   Bib == none -> Bs = [] ; Bs = [bibliography(Bib)] ),
    append([Fs, Arrows, Bs], Facts).

node_fact(node(Id, Kind, Title, _, _, _), node(Id, Kind, Title)).
node_fact(node(Id, _, _, _, X, Y), position(Id, X, Y)).
node_fact(node(Id, _, _, Text, _, _), text(Id, Text)) :-
    Text \== "".

%!  load_doc(+File, -Doc)
%!  load_doc(+File, -Doc, -Bib)
%   The file is read as data, never consulted. Also reads the earlier
%   versions, where the document was a single term: version 1 used Italian
%   names for the kinds, and both had only solid arrows without a label.

load_doc(File, Doc) :-
    load_doc(File, Doc, _).

load_doc(File, Doc, Bib) :-
    setup_call_cleanup(
        open(File, read, In, [encoding(utf8)]),
        read_facts(In, Facts0),
        close(In)),
    (   select(bibliography(Bib0), Facts0, Facts), atom(Bib0)
    ->  Bib = Bib0
    ;   Bib = none, Facts = Facts0
    ),
    (   ground(Facts),
        facts_doc(Facts, Doc),
        valid_doc(Doc)
    ->  true
    ;   domain_error(logicalcompose_file, File)
    ).

read_facts(In, Facts) :-
    read_term(In, T, []),
    (   T == end_of_file
    ->  Facts = []
    ;   Facts = [T|Ts],
        read_facts(In, Ts)
    ).

facts_doc([doc(Ns0, Es)], doc(Ns, As, [])) :-
    !,
    is_list(Ns0), is_list(Es),
    maplist(upgrade_node, Ns0, Ns),
    maplist(solid_arrow, Es, As0),
    sort(As0, As).
facts_doc(Facts, Doc) :-
    forall(member(F, Facts), known_fact(F)),
    findall(node(I, K, T, S, X, Y),
            ( member(node(I, K, T), Facts),
              (   memberchk(text(I, S0), Facts) -> S = S0 ; S = "" ),
              (   memberchk(position(I, X0, Y0), Facts) -> X = X0, Y = Y0 ; X = 40, Y = 20 )
            ), Ns0),
    sort(1, @>=, Ns0, Ns),                  % as add_node/6 leaves them
    findall(arrow(A, B, S, L), member(arrow(A, B, S, L), Facts), As0),
    sort(As0, As),
    findall(I-L, member(label(I, L), Facts), Ls0),
    sort(Ls0, Ls),
    Doc0 = doc(Ns, As, Ls),
    acyclic(Doc0),
    restore_invariant(Doc0, Doc).           % the file may have been edited by hand

known_fact(node(_, _, _)).
known_fact(position(_, _, _)).
known_fact(text(_, _)).
known_fact(label(_, _)).
known_fact(arrow(_, _, _, _)).

upgrade_node(node(I,K0,T,S,X,Y), node(I,K,T,S,X,Y)) :-
    (   version_1_kind(K0, K1) -> K = K1 ; K = K0 ).

version_1_kind(sezione,      section).
version_1_kind(sottosezione, subsection).
version_1_kind(testo,        text).
