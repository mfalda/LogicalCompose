/*  LogicalCompose: the working session, the subject of the Observer pattern.

    It holds the current document, the history for "Undo" and the file. To
    follow the changes, use listen/3 of library(broadcast) on lc(Event):

      lc(document(Doc))    structure changed: nodes, positions, edges, kinds
      lc(text(Doc, Id))    only the title or text of node Id changed
      lc(file)             the file or the "unsaved" state changed
      lc(closed)           the window was closed (sent by the window)

    It does not depend on XPCE: graph and text are just two of the observers.
*/
:- module(lc_session,
          [ session_reset/0,
            session_doc/1,          % -Doc
            session_file/1,         % -File, fails if there is none
            session_dirty/0,
            session_do/2,           % +Action, -Result
            session_edit/4,         % +Id, +Kind, +Title, +Text
            session_end_edit/0,
            session_undo/0,         % fails if there is nothing to undo
            session_load/1,         % +File
            session_save/1          % +File
          ]).
:- use_module(library(broadcast)).
:- use_module(lc_model).

:- dynamic
    doc/1,                          % current document
    past/1,                         % previous states, most recent first
    file/1,
    dirty/0,
    editing/1.                      % node being typed in

session_doc(Doc) :- doc(Doc), !.
session_file(F)  :- file(F), !.
session_dirty    :- dirty, !.

session_reset :-
    empty_doc(Doc),
    start(Doc).

start(Doc) :-
    forall(member(G, [past(_), file(_), dirty, editing(_)]), retractall(G)),
    set_doc(Doc),
    broadcast(lc(document(Doc))),
    broadcast(lc(file)).

set_doc(Doc) :-
    retractall(doc(_)),
    assertz(doc(Doc)).

set_dirty :-
    (   dirty -> true ; assertz(dirty), broadcast(lc(file)) ).

change(Old, New) :-
    asserta(past(Old)),
    retractall(editing(_)),
    set_doc(New),
    set_dirty,
    broadcast(lc(document(New))).

%!  session_do(+Action, -Result) is semidet.
%
%   Action                       Result
%   add(Kind, Title, X-Y)        ok(Id)
%   delete(Id), disconnect(A-B)  ok
%   move(Id, X-Y)                ok | constraint(A-B)
%   reorder(Id, Before)          ok | constraint(A-B)
%   connect(A-B)                 ok | exists | cycle(Ids)
%   arrange(Positions)           ok; fails if the text order would change

session_do(Action, Result) :-
    session_doc(Doc),
    act(Action, Doc, R),
    (   R = ok(New), New == Doc -> Result = ok
    ;   R = ok(New)          -> change(Doc, New), Result = ok
    ;   R = ok(New, Id)      -> change(Doc, New), Result = ok(Id)
    ;   Result = R
    ),
    !.

act(add(K, T, Pos), D, ok(New, Id)) :- add_node(D, K, T, Pos, New, Id).
act(delete(Id), D, ok(New))         :- delete_node(D, Id, New).
act(disconnect(E), D, ok(New))      :- delete_edge(D, E, New).
act(move(Id, Pos), D, R)            :- move_node(D, Id, Pos, R).
act(reorder(Id, Before), D, R)      :- move_in_order(D, Id, Before, R).
act(connect(E), D, R)               :- add_edge(D, E, R).
act(arrange(Ps), D, ok(New))        :- arrange(D, Ps, New).

%!  session_edit(+Id, +Kind, +Title, +Text)
%   A series of changes to the same node counts as a single "Undo" step,
%   until session_end_edit/0 or another action.

session_edit(Id, Kind, Title, Text) :-
    session_doc(Doc),
    doc_node(Doc, Id, node(Id, K0, T0, S0, _, _)),
    !,
    (   k(Kind, Title, Text) == k(K0, T0, S0)
    ->  true
    ;   update_node(Doc, Id, Kind, Title, Text, New),
        (   editing(Id)
        ->  true
        ;   retractall(editing(_)),
            assertz(editing(Id)),
            asserta(past(Doc))
        ),
        set_doc(New),
        set_dirty,
        (   Kind == K0
        ->  broadcast(lc(text(New, Id)))
        ;   broadcast(lc(document(New)))
        )
    ).

session_end_edit :-
    retractall(editing(_)).

session_undo :-
    retract(past(Doc)),
    !,
    retractall(editing(_)),
    set_doc(Doc),
    set_dirty,
    broadcast(lc(document(Doc))).

session_load(File0) :-
    load_doc(File0, Doc),
    absolute_file_name(File0, File),
    start(Doc),
    assertz(file(File)),
    broadcast(lc(file)).

session_save(File) :-
    session_doc(Doc),
    save_doc(File, Doc),
    retractall(file(_)),
    assertz(file(File)),
    retractall(dirty),
    broadcast(lc(file)).
