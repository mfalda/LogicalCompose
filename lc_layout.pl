/*  LogicalCompose: automatic layout of the graph.

    Graphviz (dot) decides where the nodes go, through the library that comes
    with SWI-Prolog; XPCE still draws them. The height of a node decides its
    place in the text, so each node gets a row of its own, in text order: the
    layout can never change the text.
*/
:- module(lc_layout,
          [ layout_positions/3      % +Doc, +Sizes, -Positions
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(graphviz_layout)).
:- use_module(lc_model).

%!  layout_positions(+Doc, +Sizes, -Positions)
%
%   Sizes is a list of Id-size(W,H), Positions a list of Id-(X-Y) with the
%   top left corner of each node, both in document units. Invisible edges
%   between consecutive nodes force dot to use one row per node; they weigh
%   nothing, so only the real arrows attract nodes sideways.

layout_positions(Doc, Sizes, Positions) :-
    Doc = doc(_, Arrows0, _),
    doc_order(Doc, Ids),
    (   Ids == []
    ->  Positions = []
    ;   maplist(gv_node(Sizes), Ids, Nodes),
        maplist(gv_edge, Arrows0, Arrows),
        findall(edge(A, B, [style=invis, weight=0]), nextto(A, B, Ids), Rows),
        append(Arrows, Rows, Edges),
        graphviz_layout(graph([nodesep=0.5, ranksep=0.4], Nodes, Edges),
                        layout(_, Places, _)),
        maplist(corner(Sizes), Places, Positions)
    ).

gv_node(Sizes, Id, node(Id, Size, [])) :-
    memberchk(Id-Size, Sizes).

gv_edge(arrow(A, B, solid, _), edge(A, B, [])).
gv_edge(arrow(A, B, dotted, _), edge(A, B, [constraint=false])).

corner(Sizes, node(Id, point(CX, CY)), Id-(X-Y)) :-
    memberchk(Id-size(W, H), Sizes),
    X is 40+round(CX-W/2),
    Y is 20+round(CY-H/2).
