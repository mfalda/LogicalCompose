/*  LogicalCompose: the working session, the subject of the Observer pattern.

    It holds the current document, the history for "Undo" and the file. To
    follow the changes, use listen/3 of library(broadcast) on lc(Event):

      lc(document(Doc))    structure changed: nodes, positions, edges, kinds
      lc(text(Doc, Id))    only the title or text of node Id changed
      lc(file)             the file or the "unsaved" state changed
      lc(bibliography)     another .bib file, or none
      lc(article)          another title, authors or template
      lc(marks)            a paragraph has been read again, or a proposal
                           accepted
      lc(closed)           the window was closed (sent by the window)

    It does not depend on XPCE: graph and text are just two of the observers.
*/
:- module(lc_session,
          [ session_reset/0,
            session_doc/1,          % -Doc
            session_file/1,         % -File, fails if there is none
            session_dirty/0,
            session_bib/1,          % -BibFile, fails if there is none
            session_set_bib/1,      % +BibFile
            session_article/1,      % -Article, see lc_article
            session_set_article/1,  % +Article
            session_do/2,           % +Action, -Result
            session_edit/4,         % +Id, +Kind, +Title, +Text
            session_end_edit/0,
            session_marks/1,        % -Ids of the paragraphs to read again
            session_reread/1,       % +Id, or all: it has been read again
            session_proposals/1,    % -Ids of the ideas that are only proposals
            session_passages/2,     % ?Id, -Passages rewritten by the AI
            session_accept/1,       % +Id: no longer a proposal
            session_article_doc/1,  % -Doc, without the proposals
            session_article_doc/2,  % +Doc0, -Doc
            session_undo/0,         % fails if there is nothing to undo
            session_redo/0,         % fails if there is nothing to redo
            session_load/1,         % +File
            session_save/1,         % +File
            session_save_copy/3,    % +File, +Doc, +BibFile
            stored_path/3           % +Project, +File, -Path
          ]).
:- use_module(library(broadcast)).
:- use_module(library(filesex)).
:- use_module(library(apply)).
:- use_module(lc_model).
:- use_module(lc_refs).
:- use_module(lc_article).
:- use_module(lc_transitions).

:- dynamic
    doc/1,                          % current document
    past/1,                         % previous states, most recent first
    future/1,                       % states undone, most recent first
    file/1,
    dirty/0,
    bib/1,                          % absolute path of the .bib file
    article/1,                      % as in lc_article
    editing/1,                      % node being typed in
    read_after/2,                   % Id, Neighbour when it was last read
    proposal/1,                     % Id, maybe of an idea that Undo removed
    rewritten/3.                    % Id, New, Old: maybe no longer in the text

session_doc(Doc) :- doc(Doc), !.
session_file(F)  :- file(F), !.
session_dirty    :- dirty, !.
session_bib(F)   :- bib(F), !.
session_article(A) :- ( article(A0) -> A = A0 ; no_article(A) ).

session_reset :-
    empty_doc(Doc),
    start(Doc).

start(Doc) :-
    start(Doc, []).

%   Marks is a list of reread(Id, Neighbour), proposal(Id) and
%   rewritten(Id, New, Old), as stored in the file

start(Doc, Marks) :-
    forall(member(G, [past(_), future(_), file(_), dirty, bib(_), article(_), editing(_), read_after(_, _), proposal(_), rewritten(_, _, _)]), retractall(G)),
    forall(member(proposal(Id), Marks), assertz(proposal(Id))),
    forall(member(rewritten(Id, S, S0), Marks), assertz(rewritten(Id, S, S0))),
    forall(member(reread(Id, Before), Marks), assertz(read_after(Id, Before))),
    set_doc(Doc),
    broadcast(lc(document(Doc))),
    broadcast(lc(file)).

set_doc(Doc) :-
    retractall(doc(_)),
    assertz(doc(Doc)),
    session_article_doc(Article),
    neighbours(Article, Pairs),             % a new paragraph needs no mark
    forall(( member(Id-Before, Pairs), \+ read_after(Id, _) ),
           assertz(read_after(Id, Before))).

%   Marks are computed: they go away if the old neighbour comes back

session_marks(Ids) :-
    findall(Id, marked(Id, _), Ids).

marked(Id, Before) :-
    session_article_doc(Doc),
    neighbours(Doc, Pairs),
    member(Id-Now, Pairs),
    read_after(Id, Before),
    Before \== Now.

session_reread(Which) :-
    session_article_doc(Doc),
    neighbours(Doc, Pairs),
    forall(( marked(Id, _), ( Which == all ; Which == Id ) ),
           ( memberchk(Id-Now, Pairs),
             retractall(read_after(Id, _)),
             assertz(read_after(Id, Now)) )),
    set_dirty,
    broadcast(lc(marks)).

%!  session_proposals(-Ids)
%!  session_passages(?Id, -Passages)
%!  session_accept(+Id)
%!  session_article_doc(-Doc)
%!  session_article_doc(+Doc0, -Doc)
%
%   A proposal is an idea written by the AI. It is saved with the others, but
%   it is not part of the article until the user accepts it: the .tex, the PDF,
%   the RDF and the marks above use session_article_doc/1. Accepting is not an
%   "Undo" step: the document does not change.
%
%   The AI may also rewrite a passage of an idea: Passages is a list of
%   New-Old. Until it is accepted, the article has Old in the place of New. A
%   passage is found by its text: when the user or Undo changes it, it is no
%   longer a proposal.

session_proposals(Ids) :-
    session_doc(Doc),
    findall(Id, ( proposal(Id), once(doc_node(Doc, Id, _)) ), Ids).

session_passages(Id, Passages) :-
    session_doc(Doc),
    passages(Doc, Id, Passages).

passages(Doc, Id, Passages) :-
    findall(I, rewritten(I, _, _), Is0),
    sort(Is0, Is),
    member(Id, Is),
    once(doc_node(Doc, Id, node(_, _, _, Text, _, _))),
    findall(New-Old,
            ( rewritten(Id, New, Old), once(sub_string(Text, _, _, _, New)) ),
            Passages),
    Passages \== [].

session_accept(Id) :-
    (   retract(proposal(Id)) -> true ; once(session_passages(Id, _)) ),
    !,
    retractall(rewritten(Id, _, _)),
    session_doc(Doc),
    (   doc_node(Doc, Id, node(_, section, _, _, _, _)),    % with the text just below it
        block(Doc, Id, [_, Next|_])
    ->  retractall(proposal(Next))
    ;   true
    ),
    set_doc(Doc),
    set_dirty,
    broadcast(lc(marks)).

session_article_doc(Doc) :-
    session_doc(Doc0),
    session_article_doc(Doc0, Doc).

session_article_doc(Doc0, Doc) :-
    findall(Id, ( proposal(Id), once(doc_node(Doc0, Id, _)) ), Ids),
    foldl(without, Ids, Doc0, Doc1),
    findall(Id-Ps, passages(Doc1, Id, Ps), Pairs),
    foldl(with_originals, Pairs, Doc1, Doc).

with_originals(Id-Passages, Doc0, Doc) :-
    doc_node(Doc0, Id, node(_, _, _, Text0, _, _)),
    foldl(original, Passages, Text0, Text),
    set_text(Id-Text, Doc0, Doc).

original(New-Old, Text0, Text) :-
    (   once(sub_string(Text0, B, _, A, New))
    ->  sub_string(Text0, 0, B, _, Before),
        sub_string(Text0, _, A, 0, After),
        atomics_to_string([Before, Old, After], Text)
    ;   Text = Text0
    ).

atomics_to_string(Parts, Text) :-
    atomic_list_concat(Parts, A),
    atom_string(A, Text).

without(Id, Doc0, Doc) :-
    delete_node(Doc0, Id, Doc).

set_dirty :-
    (   dirty -> true ; assertz(dirty), broadcast(lc(file)) ).

change(Old, New) :-
    asserta(past(Old)),
    retractall(future(_)),
    retractall(editing(_)),
    set_doc(New),
    set_dirty,
    broadcast(lc(document(New))).

%!  session_do(+Action, -Result) is semidet.
%
%   Action                       Result
%   add(Kind, Title, X-Y)        ok(Id)
%   add(Kind, Title, Text, X-Y)  the same
%   propose(Of, Label, Title, Text, X-Y)  ok(Id); a proposal, with a dotted
%                                arrow from the idea Of
%   propose_all(Items)           ok(Id) of the first; Items is a list of
%                                item(Kind, Title, Text, X-Y), all proposals
%   rewrite(Id, Start, Length, New)  ok; New is a proposal for that passage
%   put_back(Id)                 ok; the passages as they were before that
%   delete(Id), disconnect(A-B)  ok
%   disconnect(A-B, Style)       ok
%   move(Id, X-Y)                ok | constraint(A-B)
%   move_block(Id, X-Y)          the same, with all that is in a section
%   reorder(Id, Before)          ok | constraint(A-B)
%   connect(A-B)                 ok | exists | cycle(Ids)
%   connect(A-B, Style)          the same; the one above is for solid
%   connect(A-B, Style, Texts)   ok | cycle(Ids); also changes the texts, a
%                                list of Id-Text. A dotted arrow is not added:
%                                the reference in the text takes its place
%   change_arrow(A-B, Style0, Style, Label, Why)  the same as connect(A-B);
%                                Why is why(Text, By), or same
%   whys(List)                   ok; a list of why(A-B, Style, Text, By), the
%                                reasons of arrows; those gone are left out
%   replace(Changes)             ok; a list of Id-(Title-Text)
%   arrange(Positions)           ok; fails if the text order would change

session_do(Action, Result) :-
    session_doc(Doc),
    act(Action, Doc, R),
    (   R = ok(New), New == Doc -> Result = ok
    ;   R = ok(New)          -> change(Doc, New), Result = ok
    ;   R = ok(New, Id)      -> forget_marks(Id),
                                ( Action = propose(_, _, _, _, _) -> assertz(proposal(Id)) ; true ),
                                change(Doc, New), Result = ok(Id)
    ;   R = all(New, Ids)    -> maplist(forget_marks, Ids),
                                forall(member(I, Ids), assertz(proposal(I))),
                                change(Doc, New), Ids = [Id|_], Result = ok(Id)
    ;   Result = R
    ),
    !.

forget_marks(Id) :-                         % a used number
    retractall(read_after(Id, _)),
    retractall(proposal(Id)),
    retractall(rewritten(Id, _, _)).

act(add(K, T, Pos), D, ok(New, Id)) :- add_node(D, K, T, Pos, New0, Id), relabel(New0, Id, New).
act(add(K, T, S, Pos), D, ok(New, Id)) :-
    act(add(K, T, Pos), D, ok(New0, Id)),
    set_text(Id-S, New0, New).
act(propose(Of, Label, T, S, Pos), D, ok(New, Id)) :-
    act(add(text, T, S, Pos), D, ok(New0, Id)),
    add_arrow(New0, arrow(Of, Id, dotted, Label), ok(New)).
act(propose_all(Items), D, all(New, Ids)) :-
    foldl(add_item, Items, Ids, D, New).
act(rewrite(Id, S, L, New), D0, ok(D)) :-
    doc_node(D0, Id, node(_, _, _, Text0, _, _)),
    sub_string(Text0, 0, S, _, Before),
    sub_string(Text0, S, L, A, Old),
    sub_string(Text0, _, A, 0, After),
    atomics_to_string([Before, New, After], Text),
    set_text(Id-Text, D0, D),
    retractall(rewritten(Id, _, _)),
    assertz(rewritten(Id, New, Old)).
act(put_back(Id), D0, ok(D)) :-
    passages(D0, Id, Passages),
    with_originals(Id-Passages, D0, D).
act(delete(Id), D, ok(New))         :- delete_node(D, Id, New).
act(disconnect(E), D, ok(New))      :- delete_edge(D, E, New).
act(move(Id, Pos), D, R)            :- move_node(D, Id, Pos, R).
act(move_block(Id, Pos), D, R)      :- move_block(D, Id, Pos, R).
act(reorder(Id, Before), D, R)      :- move_in_order(D, Id, Before, R).
act(connect(E), D, R)               :- add_edge(D, E, R).
act(connect(A-B, Style), D, R)      :- add_arrow(D, arrow(A, B, Style, ""), R).
act(connect(A-B, Style, Texts), D0, R) :-
    foldl(set_text, Texts, D0, D),
    (   Style == dotted
    ->  R = ok(D)
    ;   add_arrow(D, arrow(A, B, Style, ""), R0),
        (   R0 == exists -> R = ok(D) ; R = R0 )
    ).
act(disconnect(E, Style), D, ok(New)) :- delete_arrow(D, E, Style, New).
act(change_arrow(E, S0, S, L, Why), D, R) :-
    change_arrow(D, E, S0, S, L, R0),
    (   R0 = ok(D1), Why \== same
    ->  set_why(D1, E, S, Why, D2),
        R = ok(D2)
    ;   R = R0
    ).
act(whys(Whys), D0, ok(D))          :- foldl(add_why, Whys, D0, D).
act(replace(Changes), D0, ok(D))    :- foldl(replace_node, Changes, D0, D).
act(arrange(Ps), D, ok(New))        :- arrange(D, Ps, New).

add_item(item(K, T, S, Pos), Id, D0, D) :-
    act(add(K, T, S, Pos), D0, ok(D, Id)).

add_why(why(E, Style, Text, By), D0, D) :-
    (   set_why(D0, E, Style, why(Text, By), D) -> true ; D = D0 ).

replace_node(Id-(Title-Text), D0, D) :-
    doc_node(D0, Id, node(_, Kind, Title0, _, _, _)),
    update_node(D0, Id, Kind, Title, Text, D1),
    (   Title == Title0 -> D = D1 ; relabel(D1, Id, D) ).

set_text(Id-Text, D0, D) :-
    doc_node(D0, Id, node(_, Kind, Title, _, _, _)),
    update_node(D0, Id, Kind, Title, Text, D).

%!  session_edit(+Id, +Kind, +Title, +Text)
%   A series of changes to the same node counts as a single "Undo" step,
%   until session_end_edit/0 or another action.

session_edit(Id, Kind, Title, Text) :-
    session_doc(Doc),
    doc_node(Doc, Id, node(Id, K0, T0, S0, _, _)),
    !,
    (   k(Kind, Title, Text) == k(K0, T0, S0)
    ->  true
    ;   update_node(Doc, Id, Kind, Title, Text, New0),
        (   Kind-Title == K0-T0 -> New = New0 ; relabel(New0, Id, New) ),
        (   editing(Id)
        ->  true
        ;   retractall(editing(_)),
            assertz(editing(Id)),
            asserta(past(Doc))
        ),
        retractall(future(_)),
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
    session_doc(Now),
    asserta(future(Now)),
    go_to(Doc).

%   Any other change empties what Redo could bring back

session_redo :-
    retract(future(Doc)),
    !,
    session_doc(Now),
    asserta(past(Now)),
    go_to(Doc).

go_to(Doc) :-
    retractall(editing(_)),
    set_doc(Doc),
    set_dirty,
    broadcast(lc(document(Doc))).

session_load(File0) :-
    load_doc(File0, Doc0, Settings),
    complete_labels(Doc0, Doc),
    absolute_file_name(File0, File),
    include(is_mark, Settings, Marks),
    start(Doc, Marks),
    assertz(file(File)),
    (   memberchk(bibliography(Bib0), Settings)
    ->  file_directory_name(File, Dir),
        absolute_file_name(Bib0, Bib, [relative_to(Dir)]),
        assertz(bib(Bib))
    ;   true
    ),
    article_facts(Article, Settings),
    assertz(article(Article)),
    broadcast(lc(file)),
    broadcast(lc(bibliography)).

session_save(File) :-
    session_doc(Doc),
    ( session_bib(Bib) -> true ; Bib = none ),
    session_save_copy(File, Doc, Bib),
    retractall(file(_)),
    assertz(file(File)),
    retractall(dirty),
    broadcast(lc(file)).

%!  session_save_copy(+File, +Doc, +BibFile)
%   Doc, with the title, the authors and the marks of the session. BibFile
%   may be none. The session does not change.

session_save_copy(File, Doc, Bib0) :-
    session_article(Article),
    article_facts(Article, Settings0),
    (   Bib0 \== none
    ->  stored_path(File, Bib0, Bib),
        append(Settings0, [bibliography(Bib)], Settings)
    ;   Settings = Settings0
    ),
    findall(reread(Id, Before), marked(Id, Before), Marks),
    findall(proposal(Id), ( proposal(Id), once(doc_node(Doc, Id, _)) ), Proposals),
    findall(rewritten(Id, New, Old),
            ( passages(Doc, Id, Ps), member(New-Old, Ps) ), Rewritten),
    append([Settings, Marks, Proposals, Rewritten], Facts),
    save_doc(File, Doc, Facts).

is_mark(reread(_, _)).
is_mark(proposal(_)).
is_mark(rewritten(_, _, _)).

%!  stored_path(+Project, +File, -Path)
%
%   A .bib file or an image inside the folder of the project is stored with
%   a relative path, so that the folder can be moved or synchronised.

stored_path(File0, Bib, Path) :-
    absolute_file_name(File0, File),
    file_directory_name(File, Dir),
    (   directory_file_path(Dir, Path0, Bib) -> Path = Path0 ; Path = Bib ).

%!  session_set_bib(+BibFile)
%   Not an "Undo" step: the document does not change.

session_set_bib(File0) :-
    absolute_file_name(File0, File),
    (   session_bib(File)
    ->  true
    ;   retractall(bib(_)),
        assertz(bib(File)),
        set_dirty,
        broadcast(lc(bibliography))
    ).

%!  session_set_article(+Article)
%   Not an "Undo" step either

session_set_article(Article) :-
    (   session_article(Article)
    ->  true
    ;   retractall(article(_)),
        assertz(article(Article)),
        set_dirty,
        broadcast(lc(article))
    ).
