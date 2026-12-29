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
            session_number/1,       % -N, another one for each project opened
            session_dirty/0,
            session_bib/1,          % -BibFile, fails if there is none
            session_set_bib/1,      % +BibFile
            session_article/1,      % -Article, see lc_article
            session_set_article/1,  % +Article
            session_variables/1,    % -Variables, see lc_variables
            session_variable_uses/2,    % +Name, -Uses
            session_set_variable/3, % +Old, +Variable, -Result
            session_codes/1,        % -Codes, those of the computed variables, in run order
            session_set_code/4,     % +Old, +Variable, +Code, -Result
            session_move_code/2,    % +Name, +up_or_down
            session_set_results/3,  % +Codes, +Results, -Failed
            session_stale/1,        % -Names of the computed variables out of date
            session_code_error/2,   % ?Name, ?Message of the last run
            session_trusted/0,      % the code may run
            session_trust/0,        % allow it
            preamble_text/1,        % -String, that of the .tex
            session_do/2,           % +Action, -Result
            session_edit/4,         % +Id, +Kind, +Title, +Text
            session_end_edit/0,
            session_marks/1,        % -Ids of the paragraphs to read again
            session_reread/1,       % +Id, or all: it has been read again
            session_proposals/1,    % -Ids of the ideas that are only proposals
            session_passages/2,     % ?Id, -Passages rewritten by the AI
            session_accept/1,       % +Id: no longer a proposal
            session_article_doc/1,  % -Doc, without the proposals
            session_article_doc/3,  % +Doc0, +Rewritten, -Doc
            session_settle_links/0, % arrows for the links just written
            session_unsettled/1,    % ?Id: other links typed, not drawn yet
            session_set_link_style/1,   % +Style, for labels not in the .ini
            session_link_problems/1,    % -Problems, a list of Id-Message
            session_undo/0,         % fails if there is nothing to undo
            session_redo/0,         % fails if there is nothing to redo
            session_load/1,         % +File
            session_load_blueprint/1,   % +File
            session_save/1,         % +File
            session_save_copy/4,    % +File, +Doc, +Rewritten, +BibFile
            stored_path/3           % +Project, +File, -Path
          ]).
:- use_module(library(broadcast)).
:- use_module(library(filesex)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).
:- use_module(lc_model).
:- use_module(lc_refs).
:- use_module(lc_article).
:- use_module(lc_transitions).
:- use_module(lc_variables).
:- use_module(lc_code).
:- use_module(lc_latex).
:- use_module(lc_links).

:- dynamic
    doc/1,                          % current document
    past/1,                         % previous states, most recent first, each
                                    % (Doc/Variables)-Rewritten
    future/1,                       % states undone, most recent first
    file/1,
    dirty/0,
    bib/1,                          % absolute path of the .bib file
    article/1,                      % as in lc_article
    variables/1,                    % as in lc_variables, by name
    codes/1,                        % code/4 of lc_code, in run order
    code_error/2,                   % Name, Message
    editing/1,                      % node being typed in
    unsettled/2,                    % Id, its text before other links came in
    link_style/1,                   % solid or dotted
    read_after/2,                   % Id, Neighbour when it was last read
    proposal/1,                     % Id, maybe of an idea that Undo removed
    rewritten/4.                    % Id, Start, New, Old: New is in the text at Start

session_doc(Doc) :- doc(Doc), !.
session_file(F)  :- file(F), !.
session_dirty    :- dirty, !.
session_bib(F)   :- bib(F), !.
session_article(A) :- ( article(A0) -> A = A0 ; no_article(A) ).

session_variables(Vs) :- ( variables(Vs0) -> Vs = Vs0 ; Vs = [] ).
session_codes(Cs) :- ( codes(Cs0) -> Cs = Cs0 ; Cs = [] ).
session_code_error(Name, Message) :- code_error(Name, Message).

session_reset :-
    empty_doc(Doc),
    start(Doc).

start(Doc) :-
    start(Doc, []).

%   To tell whether what ends in the background is still about this project

session_number(N) :-
    flag(lc_session_number, N, N).

%   Marks is a list of reread(Id, Neighbour), proposal(Id), variable(Name,
%   Arguments, Definition) and rewritten(Id, Start, New, Old), as stored in the file. Version 7 had no
%   Start: it is the first place with that text.

start(Doc, Marks) :-
    flag(lc_session_number, N, N+1),
    forall(member(G, [past(_), future(_), file(_), dirty, bib(_), article(_), variables(_), codes(_), code_error(_, _), editing(_), unsettled(_, _), read_after(_, _), proposal(_), rewritten(_, _, _, _)]), retractall(G)),
    forall(member(proposal(Id), Marks), assertz(proposal(Id))),
    findall(variable(N1, A, D), member(variable(N1, A, D), Marks), Variables),
    set_variables(Variables),
    findall(code(N2, L, C, S), member(code(N2, L, C, S), Marks), Codes),
    set_codes(Codes),
    convlist(stored_passage(Doc), Marks, Rewritten),
    set_passages(Rewritten),
    forall(member(reread(Id, Before), Marks), assertz(read_after(Id, Before))),
    set_doc(Doc),
    broadcast(lc(document(Doc))),
    broadcast(lc(file)).

stored_passage(Doc, Mark, rewritten(Id, Start, New, Old)) :-
    (   Mark = rewritten(Id, Start, New, Old) -> true
    ;   Mark = rewritten(Id, New, Old)
    ),
    node_text(Doc, Id, Text),
    once(sub_string(Text, Start, _, _, New)).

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
%!  session_article_doc(+Doc0, +Rewritten, -Doc)
%
%   A proposal is an idea written by the AI. It is saved with the others, but
%   it is not part of the article until the user accepts it: the .tex, the PDF,
%   the RDF and the marks above use session_article_doc/1. Accepting is not an
%   "Undo" step: the document does not change.
%
%   The AI may also rewrite a passage of an idea: Passages is a list of
%   passage(Start, New, Old), in text order. Until it is accepted, the article
%   has Old in the place of New. Start follows the changes around the passage;
%   when the user changes the passage itself, it is no longer a proposal.
%   Rewritten is a list of rewritten(Id, Start, New, Old).

session_proposals(Ids) :-
    session_doc(Doc),
    findall(Id, ( proposal(Id), once(doc_node(Doc, Id, _)) ), Ids).

session_passages(Id, Passages) :-
    rewritten_now(Rewritten),
    passages(Rewritten, Id, Passages).

rewritten_now(Rewritten) :-
    findall(rewritten(Id, S, New, Old), rewritten(Id, S, New, Old), Rewritten).

passages(Rewritten, Id, Passages) :-
    findall(Id-passage(S, New, Old), member(rewritten(Id, S, New, Old), Rewritten), Pairs0),
    sort(Pairs0, Pairs),
    group_pairs_by_key(Pairs, Groups),
    member(Id-Passages, Groups).

set_variables(Variables0) :-
    sort(1, @<, Variables0, Variables),     % a name twice only if written by hand
    retractall(variables(_)),
    assertz(variables(Variables)).

%   A code whose variable is not there, as after writing the file by hand,
%   gets one; a name has only one code

set_codes(Codes0) :-
    sort(1, @<, Codes0, Once),
    include([C]>>memberchk(C, Once), Codes0, Codes),
    retractall(codes(_)),
    assertz(codes(Codes)),
    session_variables(Vs0),
    findall(variable(Name, 0, Unknown),
            ( unknown_value(Unknown), member(code(Name, _, _, _), Codes),
              \+ memberchk(variable(Name, _, _), Vs0) ),
            New),
    ( New == [] -> true ; append(Vs0, New, Vs), set_variables(Vs) ).

unknown_value("\\textbf{??}").

set_passages(Rewritten) :-
    retractall(rewritten(_, _, _, _)),
    maplist(assertz, Rewritten).

%   Doc has taken the place of Doc0: the passages that are still there, each
%   with its new place. The text up to the end of the passage is the same, or
%   the text from its start is; if there are changes on both sides, such as
%   those of "Replace all", the passage is counted among its equals.

follow(Doc0, Doc, Rewritten0, Rewritten) :-
    convlist(followed(Doc0, Doc), Rewritten0, Rewritten).

followed(Doc0, Doc, rewritten(Id, S0, New, Old), rewritten(Id, S, New, Old)) :-
    node_text(Doc0, Id, Text0),
    node_text(Doc, Id, Text),
    string_length(New, L),
    E is S0+L,
    sub_string(Text0, 0, E, _, Until),
    sub_string(Text0, S0, _, 0, From),
    (   string_concat(Until, _, Text)
    ->  S = S0
    ;   sub_string(Text, S, _, 0, From)
    ->  true
    ;   places(New, Text0, Ss0),
        places(New, Text, Ss),
        same_length(Ss0, Ss),
        nth1(N, Ss0, S0),
        nth1(N, Ss, S)
    ),
    !.

places(Part, Text, Starts) :-
    findall(S, sub_string(Text, S, _, _, Part), Starts).

node_text(Doc, Id, Text) :-
    once(doc_node(Doc, Id, node(_, _, _, Text, _, _))).

session_accept(Id) :-
    (   retract(proposal(Id)) -> true ; once(rewritten(Id, _, _, _)) ),
    !,
    accept_passages(Id),
    session_doc(Doc),
    forall(heading_and_text(Doc, Id, Other), retractall(proposal(Other))),
    set_doc(Doc),
    set_dirty,
    broadcast(lc(marks)).

%   Also in the states of Undo and Redo: they would make it grey again

accept_passages(Id) :-
    findall(New-Old, retract(rewritten(Id, _, New, Old)), Accepted),
    findall(D-Rs, retract(past(D-Rs)), Past),
    findall(D-Rs, retract(future(D-Rs)), Future),
    forall(member(D-Rs0, Past),
           ( exclude(accepted(Id, Accepted), Rs0, Rs), assertz(past(D-Rs)) )),
    forall(member(D-Rs0, Future),
           ( exclude(accepted(Id, Accepted), Rs0, Rs), assertz(future(D-Rs)) )).

accepted(Id, Accepted, rewritten(Id, _, New, Old)) :-
    memberchk(New-Old, Accepted).

%   A heading and its text, proposed together (propose_all), are accepted
%   together: they have consecutive numbers

heading_and_text(Doc, Id, Other) :-
    (   Heading = Id, Text is Id+1, Other = Text
    ;   Text = Id, Heading is Id-1, Other = Heading
    ),
    doc_node(Doc, Heading, node(_, section, _, _, _, _)),
    doc_node(Doc, Text, node(_, text, _, _, _, _)),
    doc_order(Doc, Ids),
    nextto(Heading, Text, Ids).

session_article_doc(Doc) :-
    session_doc(Doc0),
    rewritten_now(Rewritten),
    session_article_doc(Doc0, Rewritten, Doc).

session_article_doc(Doc0, Rewritten, Doc) :-
    findall(Id, ( proposal(Id), once(doc_node(Doc0, Id, _)) ), Ids),
    foldl(without, Ids, Doc0, Doc1),
    findall(Id-Ps, ( passages(Rewritten, Id, Ps), once(doc_node(Doc1, Id, _)) ), Pairs),
    foldl(with_originals, Pairs, Doc1, Doc2),
    doc_without_links(Doc2, Doc).

with_originals(Id-Passages, Doc0, Doc) :-
    node_text(Doc0, Id, Text0),
    originals(Passages, Text0, Text),
    set_text(Id-Text, Doc0, Doc).

%   From the last one, so that the places of the others stay the same

originals([], Text, Text).
originals([passage(S, New, Old)|Ps], Text0, Text) :-
    originals(Ps, Text0, Text1),
    string_length(New, L),
    replaced(Text1, S, L, Old, Text).

replaced(Text0, S, L, New, Text) :-
    sub_string(Text0, 0, S, _, Before),
    sub_string(Text0, S, L, A, _),
    sub_string(Text0, _, A, 0, After),
    atomics_to_string([Before, New, After], Text).

without(Id, Doc0, Doc) :-
    delete_node(Doc0, Id, Doc).

set_dirty :-
    (   dirty -> true ; assertz(dirty), broadcast(lc(file)) ).

change(Old, New) :-
    rewritten_now(Rs0),
    follow(Old, New, Rs0, Rs),
    change(Old, New, Rs).

change(Old, New, Rewritten) :-
    rewritten_now(Rs0),
    push_past(Old, Rs0),
    now(New, Rewritten).

push_past(Doc, Rewritten) :-
    state_variables(Vs),
    asserta(past((Doc/Vs)-Rewritten)),
    retractall(future(_)),
    retractall(editing(_)).

now(Doc, Rewritten) :-
    set_passages(Rewritten),
    set_doc(Doc),
    set_dirty,
    broadcast(lc(document(Doc))).

%!  session_do(+Action, -Result) is semidet.
%
%   Action                       Result
%   add(Kind, Title, X-Y)        ok(Id)
%   add(Kind, Title, Text, X-Y)  the same
%   propose(Of, Label, Title, Text, X-Y)  ok(Id); a proposal, with a dotted
%                                arrow from the idea Of
%   propose_all(Items)           ok(Id) of the first; Items is a list of
%                                item(Kind, Title, Text, X-Y), all proposals
%   rewrite(Id, Start, Length, New)  ok; New is a proposal for that passage.
%                                Fails if part of it is already a proposal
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
%   note(Id, Text) ok; a note on an idea, "" removes it
%   replace(Changes)             ok; a list of Id-(Title-Text)
%   arrange(Positions)           ok; fails if the text order would change
%   write_links                  ok; writes in the texts all the arrows that
%                                are only in the graph, but for the proposals

session_do(Action, Result) :-
    session_settle_links,
    session_doc(Doc),
    act(Action, Doc, R0),
    in_step(Action, Doc, R0, R),
    (   R = ok(New), New == Doc -> Result = ok
    ;   R = ok(New)          -> change(Doc, New), Result = ok
    ;   R = rewritten(New, Rs) -> change(Doc, New, Rs), Result = ok
    ;   R = ok(New, Id)      -> forget_marks(Id),
                                ( Action = propose(_, _, _, _, _) -> assertz(proposal(Id)) ; true ),
                                change(Doc, New), Result = ok(Id)
    ;   R = all(New, Ids)    -> maplist(forget_marks, Ids),
                                forall(member(I, Ids), assertz(proposal(I))),
                                change(Doc, New), Ids = [Id|_], Result = ok(Id)
    ;   Result = R
    ),
    !.

%   Arrows and links (see lc_links) after an action on Doc0

in_step(Action, Doc0, R0, R) :-
    (   R0 = ok(D0)         -> R = ok(D)
    ;   R0 = ok(D0, Id)     -> R = ok(D, Id)
    ;   R0 = all(D0, Ids)   -> R = all(D, Ids)
    ;   R0 = rewritten(D0, Rs0) -> R = rewritten(D, Rs)
    ;   D0 = none, R = R0
    ),
    (   D0 == none
    ->  true
    ;   write_from(Action, Doc0, From),
        links_in_step(Doc0, From, D0, D),
        (   R0 = rewritten(_, _) -> follow(D0, D, Rs0, Rs) ; true )
    ).

%   The arrows that are new with respect to From are written in the texts. Not
%   those of a proposal: its idea is not in the article yet.

write_from(propose(_, _, _, _, _), _, none) :- !.
write_from(propose_all(_), _, none) :- !.
write_from(write_links, doc(Ns, As0, Ls), doc(Ns, As, Ls)) :-
    !,
    include(of_proposal, As0, As).
write_from(_, Doc, Doc).

of_proposal(arrow(A, B, _, _)) :-
    ( proposal(A) ; proposal(B) ),
    !.

%   The numbers in Doc1 are still those of Doc0

links_in_step(Doc0, From, Doc1, Doc) :-
    doc_order(Doc0, Order0),
    Doc0 = doc(Ns0, _, _),
    foldl(links_changed(Order0), Ns0, Doc1, Doc2),
    (   From == none
    ->  Doc3 = Doc2
    ;   arrows_to_links(From, Doc2, Order0, Doc3)
    ),
    doc_order(Doc3, Order),
    renumber_links(Doc3, Order0, Order, Doc4),
    draw_and_number(Doc4, Order, Doc).

links_changed(Order, node(Id, _, _, Text0, _, _), Doc0, Doc) :-
    (   node_text(Doc0, Id, Text),
        Text \== Text0
    ->  links_to_arrows(Id, Text0, Order, Doc0, Doc)
    ;   Doc = Doc0
    ).

draw_and_number(Doc0, Order0, Doc) :-
    ( link_style(Style) -> true ; Style = solid ),
    draw_links(Doc0, Order0, Style, Doc1),
    doc_order(Doc1, Order),
    renumber_links(Doc1, Order0, Order, Doc).

%!  session_settle_links
%
%   Draw, delete and rename arrows for the links written in the texts since the
%   last time. It is not a new "Undo" step, but part of the last one. The window
%   decides when a link has been typed to the end; every other change settles
%   them too.

session_settle_links :-
    findall(Id-Text, retract(unsettled(Id, Text)), Changed),
    session_doc(Doc0),
    doc_order(Doc0, Order),
    foldl(settle(Order), Changed, Doc0, Doc1),
    draw_and_number(Doc1, Order, Doc),
    (   Doc == Doc0
    ->  true
    ;   rewritten_now(Rs0),
        follow(Doc0, Doc, Rs0, Rs),
        now(Doc, Rs)
    ).

session_unsettled(Id) :-
    unsettled(Id, _).

settle(Order, Id-Text0, Doc0, Doc) :-
    links_to_arrows(Id, Text0, Order, Doc0, Doc).

session_set_link_style(Style) :-
    retractall(link_style(_)),
    assertz(link_style(Style)).

session_link_problems(Problems) :-
    session_doc(Doc),
    ( link_style(Style) -> true ; Style = solid ),
    link_problems(Doc, Style, Problems).

forget_marks(Id) :-                         % a used number
    retractall(read_after(Id, _)),
    retractall(proposal(Id)).

act(add(K, T, Pos), D, ok(New, Id)) :- add_node(D, K, T, Pos, New0, Id), relabel(New0, Id, New).
act(add(K, T, S, Pos), D, ok(New, Id)) :-
    act(add(K, T, Pos), D, ok(New0, Id)),
    set_text(Id-S, New0, New).
act(propose(Of, Label, T, S, Pos), D, ok(New, Id)) :-
    act(add(text, T, S, Pos), D, ok(New0, Id)),
    add_arrow(New0, arrow(Of, Id, dotted, Label), ok(New)).
act(propose_all(Items), D, all(New, Ids)) :-
    foldl(add_item, Items, Ids, D, New).
act(rewrite(Id, S, L0, New0), D0, rewritten(D, [rewritten(Id, S, New, Old)|Rs])) :-
    node_text(D0, Id, Text0),
    sub_string(Text0, S, L0, _, Old0),
    without_links(New0, New1),
    passage_links(Old0, Old1, Links),       % they stay, after the passage
    (   Links == ""
    ->  L = L0, Old = Old1, New = New1
    ;   split_string(Old0, "", " \t\r\n", [Middle]),
        once(sub_string(Old0, B, L1, _, Middle)),
        L is B+L1,
        trim_end(Old1, Old),
        trim_end(New1, New)
    ),
    rewritten_now(Rs0),
    string_concat(New, Links, NewLinks),
    string_length(NewLinks, LNew),
    maplist(shift_passage(Id, S, L, LNew), Rs0, Rs),
    replaced(Text0, S, L, NewLinks, Text),
    set_text(Id-Text, D0, D).
act(put_back(Id), D0, rewritten(D, Rs)) :-
    rewritten_now(Rs0),
    passages(Rs0, Id, Passages),
    with_originals(Id-Passages, D0, D),
    exclude(passage_of(Id), Rs0, Rs).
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
act(note(Id, Text), D0, ok(D)) :- set_note(D0, Id, Text, D).
act(replace(Changes), D0, ok(D))    :- foldl(replace_node, Changes, D0, D).
act(arrange(Ps), D, ok(New))        :- arrange(D, Ps, New).
act(write_links, D, ok(D)).

trim_end(S0, S) :-
    split_string(S0, "", " \t\r\n", [Middle]),
    once(sub_string(S0, B, L, _, Middle)),
    E is B+L,
    sub_string(S0, 0, E, _, S).

passage_of(Id, rewritten(Id, _, _, _)).

shift_passage(Id, S, L, LNew, rewritten(Id, S0, PNew, POld), rewritten(Id, S1, PNew, POld)) :-
    !,
    string_length(PNew, L0),
    ( S + L =< S0, (L > 0 ; LNew > 0)
    -> S1 is S0 - L + LNew
    ; (L0 > 0 -> S >= S0 + L0 ; S > S0),
        S1 = S0
    ).
shift_passage(_, _, _, _, R, R).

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

%!  session_variable_uses(+Name, -Uses)
%
%   Uses is a list, in text order, of the Ids of the ideas with \Name in the
%   title or in the text; then article, if it is in "Title and authors",
%   variable(Other) for each definition with it, and proposal(Id) for a grey
%   passage.

session_variable_uses(Name, Uses) :-
    session_doc(Doc),
    doc_order(Doc, Ids),
    V = [variable(Name, 0, "")],
    findall(Id, ( member(Id, Ids), doc_node(Doc, Id, node(_, _, T, S, _, _)),
                  once(( member(X, [T, S]), variables_used(V, X, [_]) )) ), InDoc),
    session_article(article(Title, Authors, _, Keywords)),
    findall(X, ( X = Title ; member(author(A, B, C), Authors), member(X, [A, B, C])
               ; member(X, Keywords) ), Xs),
    ( member(X, Xs), variables_used(V, X, [_]) -> InArticle = [article] ; InArticle = [] ),
    session_variables(Variables),
    findall(variable(O), ( member(variable(O, _, D), Variables), variables_used(V, D, [_]) ), InOthers),
    findall(proposal(Id), ( rewritten(Id, _, New, Old),
                            once(( member(X, [New, Old]), variables_used(V, X, [_]) )) ), InGrey0),
    sort(InGrey0, InGrey),
    append([InDoc, InArticle, InOthers, InGrey], Uses).

%!  session_set_variable(+Old, +Variable, -Result)
%
%   One "Undo" step. Old is the name of an existing variable, or none for a new
%   one; Variable may be none, to delete the old one. If Old gets another name,
%   it changes in all the ideas and definitions; if it is deleted, its value
%   takes its place there. Result is ok, or article, proposal(Id) or arguments if
%   that would leave a use behind: in "Title and authors", which is not part of
%   "Undo", in a passage not yet accepted, or with arguments. The caller has
%   checked Variable with variable_problem/5.

session_set_variable(Old, Variable, Result) :-
    set_variable(Old, Variable, keep, Result).

%!  session_set_code(+Old, +Variable, +Code, -Result)
%   As session_set_variable/3, also in one "Undo" step: Code is Language-Text,
%   or none for a variable that is no longer computed. A new code goes last.

session_set_code(Old, Variable, Code, Result) :-
    keeping_trust(set_variable(Old, Variable, Code, Result)).

set_variable(Old, Variable, Code, Result) :-
    session_settle_links,
    session_variables(Variables0),
    ( Old == none -> Uses = [], Rest = Variables0
    ; once(select(variable(Old, N, Value), Variables0, Rest)), session_variable_uses(Old, Uses)
    ),
    (   Variable = variable(Old, _, _)
    ->  Change = same
    ;   Variable = variable(New, _, _)
    ->  Change = rename_in(Old, New)
    ;   Change = value_in(Old, Value)
    ),
    (   Change \== same, member(Result, [article, proposal(_)]), memberchk(Result, Uses)
    ->  true
    ;   Variable == none, N > 0, Uses \== []
    ->  Result = arguments
    ;   Result = ok,
        session_doc(Doc0),
        (   Change == same
        ->  Doc = Doc0, Variables1 = Rest
        ;   include(integer, Uses, Ids),
            foldl(change_in(Change), Ids, Doc0, Doc1),
            links_in_step(Doc0, none, Doc1, Doc),
            maplist(change_definition(Change), Rest, Variables1)
        ),
        ( Variable == none -> Variables = Variables1 ; Variables = [Variable|Variables1] ),
        rewritten_now(Rs0),
        follow(Doc0, Doc, Rs0, Rs),
        push_past(Doc0, Rs0),
        session_codes(Codes0),
        new_codes(Code, Old, Variable, Codes0, Codes),
        set_variables(Variables),
        set_codes(Codes),
        retractall(code_error(Old, _)),
        now(Doc, Rs)
    ).

new_codes(keep, Old, Variable, Codes0, Codes) :-
    (   select(code(Old, L, C, S), Codes0, code(New, L, C, S), Codes1)
    ->  (   Variable = variable(New, _, _) -> Codes = Codes1
        ;   exclude({Old}/[code(N, _, _, _)]>>(N == Old), Codes0, Codes)
        )
    ;   Codes = Codes0
    ).
new_codes(none, Old, _, Codes0, Codes) :-
    exclude({Old}/[code(N, _, _, _)]>>(N == Old), Codes0, Codes).
new_codes(Language-Text, Old, variable(New, _, _), Codes0, Codes) :-
    (   select(code(Old, _, _, S), Codes0, code(New, Language, Text, S), Codes)
    ->  true
    ;   append(Codes0, [code(New, Language, Text, "")], Codes)
    ).

%!  session_move_code(+Name, +Where) is semidet.
%   One place up or down in the order in which the codes run

session_move_code(Name, Where) :-
    session_codes(Codes0),
    move(Where, Name, Codes0, Codes),
    keeping_trust(( session_doc(Doc),
                    rewritten_now(Rs),
                    push_past(Doc, Rs),
                    set_codes(Codes),
                    now(Doc, Rs) )).

move(up, Name, Codes0, Codes) :-
    append(Before, [A, B|After], Codes0),
    B = code(Name, _, _, _),
    !,
    append(Before, [B, A|After], Codes).
move(down, Name, Codes0, Codes) :-
    append(Before, [A, B|After], Codes0),
    A = code(Name, _, _, _),
    !,
    append(Before, [B, A|After], Codes).

%!  session_set_results(+Run, +Results, -Failed)
%
%   The results of run_codes/3 on Run, in one "Undo" step. Failed are
%   Name-Message: such a variable keeps its value and stays out of date. What
%   was changed while the code ran is left out of date too.

session_set_results(Run, Results, Failed) :-
    session_settle_links,
    session_codes(Codes0),
    session_variables(Variables0),
    code_stamps(Run, Then),
    code_stamps(Codes0, Now),
    preamble_text(Preamble),
    foldl(result(Then, Now, Preamble), Results, Variables0-Codes0-[], Variables-Codes-Failed0),
    reverse(Failed0, Failed),
    retractall(code_error(_, _)),
    forall(member(Name-Message, Failed), assertz(code_error(Name, Message))),
    (   Variables-Codes == Variables0-Codes0
    ->  broadcast(lc(marks))
    ;   session_doc(Doc),
        rewritten_now(Rs),
        push_past(Doc, Rs),
        set_variables(Variables),
        set_codes(Codes),
        now(Doc, Rs)
    ).

result(Then, Now, Preamble, Name-Result, Vs0-Cs0-Failed0, Vs-Cs-Failed) :-
    (   memberchk(Name-Stamp, Then),
        memberchk(Name-Stamp, Now),
        select(variable(Name, 0, _), Vs0, variable(Name, 0, Value), Vs1)
    ->  (   Result = ok(Value),
            \+ variable_problem(variable(Name, 0, Value), Name, Vs1, Preamble, _)
        ->  Vs = Vs1, Failed = Failed0,
            stamp(Name, Stamp, Cs0, Cs)
        ;   (   Result = ok(Bad)
            ->  variable_problem(variable(Name, 0, Bad), Name, Vs0, Preamble, Why),
                format(string(Message), "the result ~w: ~w", [Bad, Why])
            ;   Result = error(Message)
            ),
            Vs = Vs0, Failed = [Name-Message|Failed0],
            stamp(Name, "", Cs0, Cs)
        )
    ;   Vs = Vs0, Cs = Cs0, Failed = Failed0
    ).

stamp(Name, Stamp, Codes0, Codes) :-
    select(code(Name, L, C, _), Codes0, code(Name, L, C, Stamp), Codes),
    !.

session_stale(Names) :-
    session_codes(Codes),
    stale_codes(Codes, Names).

%   What the author writes here stays allowed to run

session_trusted :-
    session_codes(Codes),
    code_file(File),
    code_allowed(File, Codes).

session_trust :-
    session_codes(Codes),
    code_file(File),
    allow_code(File, Codes).

%   The preamble that the .tex will have

preamble_text(Preamble) :-
    (   session_file(File), project_preamble(File, Pre), exists_file(Pre)
    ->  read_file_to_string(Pre, Preamble, [encoding(utf8)])
    ;   default_preamble(Preamble)
    ).

code_file(File) :-
    ( file(File0) -> File = File0 ; File = none ).

:- meta_predicate keeping_trust(0).

keeping_trust(Goal) :-
    (   ( session_codes([]) ; session_trusted )
    ->  call(Goal),
        session_trust
    ;   call(Goal)
    ).

change_in(Change, Id, Doc0, Doc) :-
    doc_node(Doc0, Id, node(_, _, Title0, Text0, _, _)),
    call(Change, Title0, Title),
    call(Change, Text0, Text),
    replace_node(Id-(Title-Text), Doc0, Doc).

change_definition(Change, variable(Name, N, D0), variable(Name, N, D)) :-
    call(Change, D0, D).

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
        rewritten_now(Rs0),
        (   editing(Id)
        ->  true
        ;   retractall(editing(_)),
            assertz(editing(Id)),
            state_variables(Vs),
            asserta(past((Doc/Vs)-Rs0))
        ),
        retractall(future(_)),
        (   text_links(S0, Links), \+ text_links(Text, Links), \+ unsettled(Id, _)
        ->  assertz(unsettled(Id, S0))
        ;   true
        ),
        follow(Doc, New, Rs0, Rs),
        set_passages(Rs),
        set_doc(New),
        set_dirty,
        (   Kind == K0
        ->  broadcast(lc(text(New, Id)))
        ;   broadcast(lc(document(New)))
        )
    ).

session_end_edit :-
    session_settle_links,
    retractall(editing(_)).

session_undo :-
    session_settle_links,
    retract(past(State)),
    !,
    session_doc(Now),
    rewritten_now(Rs),
    state_variables(Vs),
    asserta(future((Now/Vs)-Rs)),
    go_to(State).

%   Any other change empties what Redo could bring back

session_redo :-
    session_settle_links,
    retract(future(State)),
    !,
    session_doc(Now),
    rewritten_now(Rs),
    state_variables(Vs),
    asserta(past((Now/Vs)-Rs)),
    go_to(State).

state_variables(Variables-Codes) :-
    session_variables(Variables),
    session_codes(Codes).

go_to((Doc/(Variables-Codes))-Rewritten) :-
    retractall(editing(_)),
    retractall(unsettled(_, _)),
    retractall(code_error(_, _)),
    set_variables(Variables),
    set_codes(Codes),
    set_passages(Rewritten),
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
    session_settle_links,                   % if written by hand in the file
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

%!  session_load_blueprint(+File)
%   A new project that starts as a copy of File: it has no file of its own yet, so
%   saving asks for a name and never overwrites the blueprint.

session_load_blueprint(File) :-
    session_load(File),
    retractall(file(_)),
    retractall(dirty),
    broadcast(lc(file)).

session_save(File) :-
    session_settle_links,
    session_doc(Doc),
    ( session_bib(Bib) -> true ; Bib = none ),
    rewritten_now(Rewritten),
    session_save_copy(File, Doc, Rewritten, Bib),
    ( session_trusted -> Trusted = true ; Trusted = false ),
    retractall(file(_)),
    assertz(file(File)),
    ( Trusted == true -> session_trust ; true ),
    retractall(dirty),
    broadcast(lc(file)).

%!  session_save_copy(+File, +Doc, +Rewritten, +BibFile)
%   Doc, with the title, the authors and the marks of the session. BibFile
%   may be none. The session does not change.

session_save_copy(File, Doc, Rewritten, Bib0) :-
    session_article(Article),
    article_facts(Article, Settings0),
    (   Bib0 \== none
    ->  stored_path(File, Bib0, Bib),
        append(Settings0, [bibliography(Bib)], Settings)
    ;   Settings = Settings0
    ),
    findall(reread(Id, Before), marked(Id, Before), Marks),
    findall(proposal(Id), ( proposal(Id), once(doc_node(Doc, Id, _)) ), Proposals),
    session_variables(Variables),
    session_codes(Codes),
    append([Settings, Variables, Codes, Marks, Proposals, Rewritten], Facts),
    save_doc(File, Doc, Facts).

is_mark(reread(_, _)).
is_mark(proposal(_)).
is_mark(variable(_, _, _)).
is_mark(code(_, _, _, _)).
is_mark(rewritten(_, _, _)).
is_mark(rewritten(_, _, _, _)).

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
