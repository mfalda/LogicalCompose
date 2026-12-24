/*  LogicalCompose: automatic layout of the graph.

    Columns by kind: headings, sub-headings, texts, then figures, tables and
    equations. The height of a node decides its place in the text, so each
    node gets a row of its own, in text order: the layout can never change
    the text.

    Texts have two columns. The second one is for those that would otherwise
    hide an arrow between two other ideas, as when A, B and C are in one
    column and an arrow goes from A to C.
*/
:- module(lc_layout,
          [ layout_positions/3      % +Doc, +Sizes, -Positions
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(assoc)).
:- use_module(library(aggregate)).
:- use_module(lc_model).
:- use_module(lc_refs).

%   Space between columns and between rows, in document units

gap(30).

%!  layout_positions(+Doc, +Sizes, -Positions)
%
%   Sizes is a list of Id-size(W,H), Positions a list of Id-(X-Y) with the
%   top left corner of each node, both in document units.

layout_positions(Doc, Sizes, Positions) :-
    doc_order(Doc, Ids),
    findall(Id-Lane, ( member(Id, Ids),
                       doc_node(Doc, Id, node(_, Kind, _, _, _, _)),
                       lane(Kind, Lane) ), Lanes0),
    rows(Ids, Sizes, 20, Ys),
    foldl(widest(Sizes), Lanes0, [], Widths),
    links(Doc, Links),
    findall(Id-box(Lane, Y, W, H),
            ( member(Id-Lane, Lanes0),
              memberchk(Id-Y, Ys), memberchk(Id-size(W, H), Sizes) ),
            Boxes0),
    list_to_assoc(Boxes0, Boxes1),
    findall(Id, member(Id-3, Lanes0), Texts),
    improve(5, Texts, Links, Widths, Boxes1, Boxes),
    assoc_to_list(Boxes, Placed),
    findall(Lane, member(_-box(Lane, _, _, _), Placed), Used0),
    sort(Used0, Used),
    include(used(Used), Widths, Columns),   % no empty column
    findall(Id-(X-Y), ( member(Id-box(Lane, Y, _, _), Placed),
                        lane_x(Columns, Lane, 30, X) ), Positions).

lane(abstract,   1).
lane(section,    1).
lane(subsection, 2).
lane(text,       3).                        % or 4
lane(figure,     5).
lane(table,      5).
lane(equation,   5).

rows([], _, _, []).
rows([Id|Ids], Sizes, Y, [Id-Y|Ys]) :-
    memberchk(Id-size(_, H), Sizes),
    gap(Gap),
    Y1 is Y+H+Gap,
    rows(Ids, Sizes, Y1, Ys).

%   Lane-Width, in order. The second column of the texts is like the first.

widest(Sizes, Id-Lane, Ws0, Ws) :-
    memberchk(Id-size(W, _), Sizes),
    widen(Lane, W, Ws0, Ws1),
    ( Lane == 3 -> widen(4, W, Ws1, Ws) ; Ws = Ws1 ).

widen(Lane, W, Ws0, Ws) :-
    (   selectchk(Lane-W0, Ws0, Ws1) -> W1 is max(W0, W) ; Ws1 = Ws0, W1 = W ),
    sort([Lane-W1|Ws1], Ws).

used(Lanes, Lane-_) :- memberchk(Lane, Lanes).

lane_x([Lane-_|_], Lane, X, X) :- !.
lane_x([_-W|Ls], Lane, X0, X) :-
    gap(Gap),
    X1 is X0+W+Gap,
    lane_x(Ls, Lane, X1, X).

%   What is drawn: arrows, and references that have no solid arrow. Hiding a
%   part of an arrow is worse.

links(Doc, Links) :-
    Doc = doc(_, As, _),
    doc_edges(Doc, Es),
    doc_refs(Doc, Refs, _),
    findall(link(A, B, 4), member(arrow(A, B, _, _), As), L1),
    findall(link(A, B, 2), ( member(ref(A, B, _), Refs),
                             \+ memberchk(A-B, Es), \+ memberchk(B-A, Es) ), L2),
    append(L1, L2, Links).

%   Move one text at a time to the other column, while it helps

improve(0, _, _, _, Boxes, Boxes) :- !.
improve(N, Texts, Links, Widths, Boxes0, Boxes) :-
    foldl(better_lane(Links, Widths), Texts, Boxes0, Boxes1),
    (   Boxes1 == Boxes0
    ->  Boxes = Boxes0
    ;   N1 is N-1,
        improve(N1, Texts, Links, Widths, Boxes1, Boxes)
    ).

better_lane(Links, Widths, Id, Boxes0, Boxes) :-
    get_assoc(Id, Boxes0, box(Lane, Y, W, H)),
    Other is 7-Lane,
    put_assoc(Id, Boxes0, box(Other, Y, W, H), Boxes1),
    cost(Id, Links, Widths, Boxes0, C0),
    cost(Id, Links, Widths, Boxes1, C1),
    (   C1 < C0 -> Boxes = Boxes1 ; Boxes = Boxes0 ).

%   Only what changes with the place of Id: its links, and those it hides

cost(Id, Links, Widths, Boxes, Cost) :-
    get_assoc(Id, Boxes, box(Lane, _, _, _)),
    aggregate_all(sum(C),
                  (   member(link(A, B, C), Links),
                      (   ( A == Id ; B == Id )
                      ->  gen_assoc(N, Boxes, _), N \== A, N \== B
                      ;   N = Id
                      ),
                      hides(N, A, B, Widths, Boxes)
                  ), Hidden),
    Cost is Hidden + (Lane-3).

%   N is over the line from the middle of A to that of B

hides(N, A, B, Widths, Boxes) :-
    get_assoc(N, Boxes, box(LN, YN, WN, HN)),
    get_assoc(A, Boxes, box(LA, YA, WA, HA)),
    get_assoc(B, Boxes, box(LB, YB, WB, HB)),
    ( YA < YB -> YN > YA, YN < YB ; YN > YB, YN < YA ),
    lane_x(Widths, LN, 0, XN), lane_x(Widths, LA, 0, XA), lane_x(Widths, LB, 0, XB),
    X1 is XA+WA/2, Y1 is YA+HA/2, X2 is XB+WB/2, Y2 is YB+HB/2,
    T1 is (YN-Y1)/(Y2-Y1), T2 is (YN+HN-Y1)/(Y2-Y1),
    XT1 is X1+T1*(X2-X1), XT2 is X1+T2*(X2-X1),
    max(XT1, XT2) > XN,
    min(XT1, XT2) < XN+WN.
