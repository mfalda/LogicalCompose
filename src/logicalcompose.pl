/*  LogicalCompose: XPCE window.

    No document state is kept here: commands go through lc_session, and the
    graph, boxes, preview and window title update by listening to its events.

    Start:  swipl-win start.pl [project.lcp]
            or, from Prolog:  ?- [logicalcompose], logicalcompose.
*/
:- module(logicalcompose, [logicalcompose/0, logicalcompose/1]).
:- encoding(utf8).
:- use_module(library(pce)).
:- use_module(library(hyper)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(broadcast)).
:- use_module(library(doc/load)).
:- use_module(lc_model).
:- use_module(lc_session).
:- use_module(lc_latex).
:- use_module(lc_layout).
:- use_module(lc_bib).
:- use_module(lc_links).
:- use_module(lc_config).
:- use_module(lc_find).
:- use_module(lc_problems).
:- use_module(lc_turtle).
:- use_module(lc_commands).
:- use_module(lc_guide).
:- use_module(lc_insert).
:- use_module(lc_synctex).
:- use_module(lc_package).
:- use_module(lc_recent).
:- use_module(lc_refs).
:- use_module(lc_article).
:- use_module(lc_variables).
:- use_module(lc_code).
:- use_module(lc_ai).
:- use_module(lc_canvas).
:- use_module(lc_texts).
:- use_module(lc_pdf).
:- use_module(lc_dialogs).


%   The window must be created in the graphics thread: with swipl-win the
%   console runs in another thread.

logicalcompose :-
    in_pce_thread_sync(open_window(_)).

logicalcompose(File) :-
    in_pce_thread_sync(( open_window(F), send(F, load, File),
                         ( session_file(_) -> add_recent(File) ; true ) )).

open_window(F) :-
    session_reset,
    new(F, lc_frame),
    send(F, open).


%   The question that waits for an answer: a number, so that the answer to one
%   that the user has stopped is not taken for that to the next one

:- dynamic ai_job/1.

%   Called for every word that arrives, in the thread that waits for them

ai_going(N) :-
    ai_job(N),
    flag(lc_ai_words, W, W+1).

ai_choices(Id, Choices) :-
    session_doc(Doc),
    doc_node(Doc, Id, node(_, Kind, _, Text, _, _)),
    session_proposals(Proposals),
    findall(Choice,
            (   memberchk(Id, Proposals),
                Choice = choice("Clear the grey: accept the proposal", accept(Id), 0)
            ;   session_passages(Id, _),
                member(Choice, [ choice("Clear the grey: accept the new text", accept(Id), 0),
                                 choice("Put the original text back", put_back(Id), 0) ])
            ;   ai_job(_),
                Choice = choice("AI: stop the answer", stop_ai, 0)
            ;   \+ ai_job(_),
                ai_command(Command, Name, _),
                ( Command == rewrite -> can_rewrite(Kind, Text) ; true ),
                ( Command == smooth -> session_marks(Marks), memberchk(Id, Marks) ; true ),
                ( Command == citations -> block_cited_keys(Doc, Id, [_|_]) ; true ),
                ( Command == matrix -> Kind == 'table', \+ normalize_space(string(""), Text) ; true ),
                Choice = choice(Name, ai(Id, Command), 0)
            ),
            Choices).

%   The answer goes in the text of the idea, not in a new one

in_place(rewrite).
in_place(unblock).
in_place(smooth).

%   The place of the first sentence of an idea whose neighbour has changed

to_smooth(Doc, Id, place(Start, Sentence)) :-
    session_marks(Marks),
    memberchk(Id, Marks),
    doc_node(Doc, Id, node(_, _, _, Text, _, _)),
    first_sentence(Text, Start, Sentence).

%   Here the model must not take its own proposals for the text of the author

without_proposals(Command, Doc0, Id, Doc) :-
    ( memberchk(Command, [unblock, smooth, citations, matrix]),
        session_article_doc(Doc),
        doc_node(Doc, Id, _)
    -> true
    ; Doc = Doc0
    ).

can_rewrite(Kind, Text) :-
    memberchk(Kind, [text, abstract, section, subsection]),
    \+ normalize_space(string(""), Text).

no_abstracts('this project has no .bib file: File > Bibliography...') :-
    \+ ( session_bib(Bib), exists_file(Bib) ),
    !.
no_abstracts('no entry of the .bib file has an abstract or a local PDF') :-
    session_bib(Bib),
    bib_abstracts(Bib, Pairs),
    \+ ( member(_-Abstract, Pairs), Abstract \== "" ).

no_citation_sources(Doc, Id, Why) :-
    ( \+ ( session_bib(Bib), exists_file(Bib) )
    -> Why = 'this project has no .bib file: File > Bibliography...'
    ; block_cited_keys(Doc, Id, Keys),
        ( Keys == []
        -> Why = 'this idea has no \\cite{...} to check'
        ; block_plain_text(Doc, Id, Context),
            bib_sources(Bib, Keys, Context, Sources),
            \+ ( member(source(_, Kind, _, _), Sources), Kind \== none )
        -> Why = 'none of the cited entries has a local PDF or an abstract in the .bib file'
        )
    ).

no_matrix_table(Doc, Id, 'select a table with contents first') :-
    \+ ( doc_node(Doc, Id, node(_, 'table', _, Text, _, _)),
         \+ normalize_space(string(""), Text) ).

%   Place is place(Start, Text) for the text selected in the box of an idea,
%   or place(end, Text) for all of it: then the new text goes at the end

place_to_rewrite(F, Doc, Id, Place) :-
    (   get(F?texts, mode, edit),
        get(F?texts, box, Id, B),
        get(B, member, body, E),
        get(E, selected_range, S-N),
        get(B, text, All),
        sub_string(All, S, N, _, Text),
        \+ normalize_space(string(""), Text)
    ->  Place = place(S, Text)
    ;   doc_node(Doc, Id, node(_, _, _, Text, _, _)),
        Place = place(end, Text)
    ).

models_in_background(F, Next) :-
    catch(ai_models(Models), E, true),
    in_pce_thread(show_models(F, E, Models, Next)).

show_models(F, E, Models, Next) :-
    (   \+ object(F) -> true
    ;   var(E)       -> send(F, models_known, Models, Next)
    ;   report_ai_error(F, E)
    ).

report_ai_error(F, E) :-
    (   ai_error(E, Msg) -> send(F?ai_bar, tell, failed, Msg)
    ;   send(F?ai_bar, tell, failed, 'AI: something went wrong, see the line below'),
        send(F, report_error, 'AI', E)
    ).

ask_in_background(F, N, Id, Command, Model, Question) :-
    catch(ai_ask(Model, Question, ai_going(N), Result), E, true),
    (   var(E) -> true ; Result = error(E) ),
    in_pce_thread(finish_question(F, N, Id, Command, Result)).

%   One arrow after the other: what has arrived is not lost if the next one fails

whys_in_background(F, N, Model, Questions) :-
    catch(ask_whys(Questions, F, N, Model), E, true),
    ( var(E) -> Error = none ; Error = E ),
    in_pce_thread(finish_whys(F, N, Error)).

ask_whys([], _, _, _).
ask_whys([Arrow-Question|Qs], F, N, Model) :-
    catch(ai_ask(Model, Question, ai_going(N), Answer), ai(invalid), Answer = none),
    in_pce_thread(add_why(F, N, Arrow, Answer)),
    ask_whys(Qs, F, N, Model).

add_why(F, N, Arrow, Answer) :-
    (   ai_job(N), object(F) -> send(F, why_found, Arrow, Answer) ; true ).

finish_whys(F, N, Error) :-
    (   ai_job(N), object(F) -> send(F, whys_done, Error) ; true ).

why_progress(Done, Total, What) :-
    (   Total =:= 1
    ->  What = "explain the arrow"
    ;   format(string(What), "explain the arrows, ~d of ~d done", [Done, Total])
    ).

is_arrow(A-B, Style, arrow(A, B, Style, _)).

is_doubt(why(_, _, _, doubt)).

written_meanwhile(Doc, why(E, Style, _, _)) :-
    arrow_why(Doc, E, Style, why(_, author)).


finish_question(F, N, Id, Command, Result) :-
    (   retract(ai_job(N)), object(F)
    ->  send(F, answered, Id, Command, Result)
    ;   true                                % stopped, or the window is closed
    ).


%   An abstract goes above all the ideas, the conclusions or a list of remarks below them

article_places(doc(Ns, _, _), Items0, Items) :-
    findall(Y, member(node(_, _, _, _, _, Y), Ns), Ys),
    (   Items0 = [item(abstract, T, S)]
    ->  min_list([90|Ys], Min),
        Y1 is Min-70,
        Items = [item(abstract, T, S, 30-Y1)]
    ;   Items0 = [item(text, T, S)]
    ->  max_list([0|Ys], Max),              % last, so that no number changes
        Y1 is Max+90,
        Items = [item(text, T, S, 30-Y1)]
    ;   Items0 = [item(K1, T1, S1), item(K2, T2, S2)],
        max_list([0|Ys], Max),
        Y1 is Max+90, Y2 is Max+160,
        Items = [item(K1, T1, S1, 30-Y1), item(K2, T2, S2, 265-Y2)]
    ).

%   The first free place at the right of an idea, a little below it: so it also
%   comes just after it in the text order

free_place(Doc, Id, X-Y) :-
    doc_node(Doc, Id, node(_, _, _, _, X0, Y0)),
    Doc = doc(Ns, _, _),
    between(0, inf, K),
    member(Right, [270, 470]),              % room for the label of the arrow
    X is X0+Right,
    Y is Y0+10+K*30,
    \+ ( member(node(_, _, _, _, X1, Y1), Ns),
         abs(X1-X) < 180, abs(Y1-Y) < 60 ),
    !.


                /*******************************
                *            WINDOW            *
                *******************************/

:- pce_begin_class(lc_frame, frame, "Graph editor for articles").

variable(arrow_style, {solid,dotted} := solid, get, "Style of the next arrows").
variable(ai_question, prolog := none, get, "Model-What-When of the question to the AI").
variable(whys,        prolog := none, get, "Done/Total-Whys, while the arrows are explained").
variable(ai_timer,    timer*,         get, "Counts the seconds until it answers").

initialise(F) :->
    send_super(F, initialise, 'LogicalCompose'),
    new(Tools, dialog),
    send(Tools, name, tools),
    fill_commands(F, Tools),
    new(P, lc_canvas),
    send(P, name, canvas),
    send(P, recogniser,
         click_gesture(left, '', double,
                       message(F, new_node_at,
                               ?(@receiver, graph_point,
                                 ?(@event, position, @receiver))))),
    send(P, recogniser,
         click_gesture(left, '', single, message(F, select_none))),
    send(P, recogniser, new(lc_pan_gesture)),
    new(D, dialog),
    send(D, name, props),
    forall(member(Give, [hor_stretch, hor_shrink]),  % a dialog has 0, and then the
           send(D?tile, Give, 100)),                  % split next to it cannot move
    send(D, append, new(TI, lc_title_item(title, ''))),
    send(TI, label, 'Title:'),
    send(TI, length, 45),
    send(D, append, new(K, menu(kind, cycle, message(F, kind_chosen)))),
    send(K, label, 'Kind:'),
    findall(Kind, kind_name(Kind, _), Kinds),
    send_list(K, append, Kinds),
    send(new(V, lc_text_panel), below, D),
    send(V, name, texts),
    new(S, dialog),
    send(S, name, status),
    send(S, append, label(reporter)),
    send(D, right, P),                  % column D-V next to the graph
    send(Tools, above, P),
    send(new(B, lc_problem_list), below, P),
    send(new(AI, lc_ai_bar), below, B),
    send(S, below, AI),
    send(B?tile, ver_stretch, 0),       % a larger window is for the graph
    send(AI, close),
    px(4, Gap),                         % the default is 4 pixels, on any display
    send(P?tile?super, border, Gap),
    send(P?tile?root, border, Gap),
    send(F, append, P),
    send(F, done_message, message(F, quit)),
    listen(F, lc(file), send(F, update_label)),
    listen(F, lc(article), send(F, article_changed)),
    listen(F, lc(bibliography), send(F, check_references)),
    send(F, show_selection),
    send(F, report, status,
         'Double-click the graph: new idea. Right-drag from one node to another: arrow. \
Drag a box by its header to move it.'),
    config_problems(Problems),
    (   Problems = [First|_]
    ->  length(Problems, NP),
        send(F, report, warning,
             'logicalcompose.ini, %d problems. The first: %s', NP, First)
    ;   true
    ).

unlink(F) :->
    unlisten(F),
    send(F, forget_question),
    send_super(F, unlink),
    broadcast(lc(closed)).

shortcut(F, Ev:event) :->
    "Called by XPCE for every key, before the text fields"::
    shortcut_command(Ev, Method),
    send(F, Method).

tool_bar(F, TB:device)     :<- get(F, member, tools, D), get(D, member, tool_bar, TB).
canvas(F, P:lc_canvas)     :<- get(F, member, canvas, P).
texts(F, P:lc_text_panel)  :<- get(F, member, texts, P).
ai_bar(F, D:lc_ai_bar)     :<- get(F, member, ai_bar, D).
title_item(F, I:text_item) :<- get(F, member, props, D), get(D, member, title, I).
kind_menu(F, M:menu)       :<- get(F, member, props, D), get(D, member, kind, M).

update_label(F) :->
    (   session_file(File)
    ->  file_base_name(File, Name)
    ;   Name = untitled
    ),
    (   session_dirty -> Mark = ' *' ; Mark = '' ),
    session_article(article(Title, _, _, _)),
    (   Title == ""
    ->  format(atom(L), 'LogicalCompose - ~w~w', [Name, Mark])
    ;   format(atom(L), '~w (~w~w) - LogicalCompose', [Title, Name, Mark])
    ),
    send(F, label, L).

bold(F) :->
    send(F, enclose, '\\textbf{', '}').

emphasis(F) :->
    send(F, enclose, '\\emph{', '}').

insert_citation(F) :->
    send(F, insert_key, cite).

insert_reference(F) :->
    send(F, insert_key, ref).

insert_key(F, Command:{cite,ref}) :->
    "In the text box with the caret"::
    (   get(F, focused_editor, E)
    ->  send(E, insert_key, Command)
    ;   send(F, report, status, 'Click in a text box first')
    ).

enclose(F, Before:char_array, After:char_array) :->
    "Around the text selected in a box"::
    (   get(F, focused_editor, E)
    ->  send(E, enclose, Before, After)
    ;   send(F, report, status, 'Click in a text box first')
    ).

find(F) :->
    "Open the dialog, with the selected text"::
    (   get(F, find_dialog, D)
    ->  true
    ;   (   get(F, focused_editor, E),
            get(E, selected_range, S-N),
            get(E?text_buffer, contents, S, N, Text),
            \+ get(Text, index, '\n', _)
        ->  true
        ;   Text = @default
        ),
        new(D, lc_find_dialog(F, Text)),
        get(F, area, area(X, Y, W, _)),
        get(D?frame, size, size(DW, _)),
        px(60, Down),
        DX is X+(W-DW)//2, DY is Y+Down,
        send(D, open, point(DX, DY))
    ),
    get(D, member, find, TI),
    send(D, keyboard_focus, TI),
    send(D?frame, expose).

find_dialog(F, D:lc_find_dialog) :<-
    get(F, hypered, find_dialog, D).

find_next(F) :->
    (   get(F, find_dialog, D)
    ->  send(D, next)
    ;   send(F, find)
    ).

find_position(F, Position:prolog) :<-
    "Id-text-Offset of the cursor, or none"::
    (   get(F, focused_editor, E),
        get(F?texts, mode, edit)
    ->  get(E?device, ident, Id),
        get(E, caret, C),
        Position = Id-text-C
    ;   Position = none
    ).

forget_cursor(F) :->
    (   get(F, focused_editor, E)
    ->  get(E, caret, C),
        send(E, selection, C, C, inactive)
    ;   true
    ),
    send(F?texts, keyboard_focus, @nil).

show_hit(F, Hit:prolog) :->
    "Select the text found and scroll to it"::
    Hit = hit(Id, Field, S, End),
    send(F, select, node(Id)),
    get(F, texts, Texts),
    send(F, forget_cursor),
    (   Field == text, get(Texts, mode, edit)
    ->  send(Texts, leave_full, Id),
        get(Texts, box, Id, B),
        get(B, member, body, E),
        send(Texts, keyboard_focus, E),
        send(E, selection, S, End, active),
        get(E, caret_area, area(_, CY, _, CH)),
        send(Texts, show_part, CY, CH)
    ;   send(Texts, show_box, Id, near)
    ).

focused_editor(F, E:lc_editor) :<-
    get(F?texts, keyboard_focus, E),
    E \== @nil,
    send(E, instance_of, lc_editor).

toggle_problems(F) :->
    send(F, toggle_list, problems).

toggle_arrows(F) :->
    "All the arrows with their reasons, in place of the errors"::
    send(F, toggle_list, arrows).

toggle_list(F, Mode:{problems,arrows}) :->
    "Show or hide the list along the bottom; if it shows something else, change that"::
    get(F, member, problems, B),
    (   get(B, mode, Mode)
    ->  send(F, toggle_height, B)
    ;   send(B, mode, Mode),
        ( get(B, shown_height, @nil) -> true ; send(F, toggle_height, B) )
    ).

toggle_height(_F, B:lc_problem_list) :->
    get(B, tile, T),
    (   get(B, shown_height, @nil)
    ->  send(B, slot, shown_height, T?ideal_height),
        send(T, ideal_height, 0)
    ;   send(T, ideal_height, B?shown_height),
        send(B, slot, shown_height, @nil)
    ),
    get(T, root, Root),
    send(Root, compute),
    send(Root, layout).

edit_article(F) :->
    "Title, authors and template, in a window"::
    send(F, commit),
    ( get(F, hypered, article_dialog, D)
    -> send(D?frame, expose)
    ; new(D, lc_article_dialog(F)),
        send(D, open_centered, F?area?center)
    ).

edit_variables(F, Id:[int]) :->
    "The author's commands, in a window; those used in idea Id stand out"::
    send(F, commit),
    session_end_edit,
    ( get(F, hypered, variables, D)
    -> send(D?frame, expose)
    ; new(D, lc_variables_dialog(F)),
        send(D, open_centered, F?area?center)
    ),
    send(D, show_idea, Id).

article_changed(F) :->
    send(F, update_label),
    send(F?texts, render),
    session_article(article(_, _, Template, Keywords)),
    (   ( Template \== "" ; Keywords \== [] ),
        session_file(File),
        project_preamble(File, Pre),
        exists_file(Pre)
    ->  file_base_name(Pre, Name),
        read_file_to_string(Pre, Preamble, [encoding(utf8)]),
        (   Keywords \== [], sets_keywords(Preamble)
        ->  send(F, report, warning,
                 '%s already writes the keywords: those set here are left out', Name)
        ;   Template \== ""
        ->  send(F, report, status,
                 'The template replaces the class set in %s; the file does not change', Name)
        ;   send(F, report, status, '')
        )
    ;   send(F, report, status, '')
    ).

%   --- fields of the selected node ---

commit(F) :->
    "Pass the contents of the fields to the session"::
    get(F, texts, Texts),
    send(Texts, flush),
    get(F, canvas, P),
    (   get(P, selection, node(Id)),
        session_doc(Doc),
        doc_node(Doc, Id, node(_, _, _, S, _, _))
    ->  get(F, title_item, TI), get(TI, selection, TV), text_to_string(TV, T),
        get(F, kind_menu, KM),  get(KM, selection, K),
        session_edit(Id, K, T, S),
        get(P, selection, Sel),
        send(Texts, mark, Sel)
    ;   true
    ),
    send(F, take_title),
    send(F, take_note),
    send(F, settle_links).

settle_links(F) :->
    "Draw the arrows for what has been written in the texts, as @{label}{number}"::
    session_doc(Doc0),
    findall(Id, session_unsettled(Id), Ids),
    get(F, texts, Texts),
    get(Texts, caret_place, Place),
    session_settle_links,
    session_doc(Doc),
    (   Doc == Doc0
    ->  true
    ;   send(Texts, put_caret, Place),
        get(F?canvas, selection, Sel),
        Doc = doc(_, As, _),
        (   Sel = edge(A-B, Style), \+ memberchk(arrow(A, B, Style, _), As)
        ->  send(F, show_only, none)
        ;   send(Texts, mark, Sel)
        )
    ),
    (   Ids == []
    ->  true
    ;   session_link_problems(Problems),
        member(Id-Msg, Problems), memberchk(Id, Ids)
    ->  send(F, report, warning, '%s', Msg)
    ;   links_drawn(Doc0, Doc, What)
    ->  send(F, report, status, '%s', What)
    ;   true
    ).

take_title(F) :->
    "The title being written in the header of a box, if there is one"::
    get(F, texts, Texts),
    (   get(Texts, title_editor, E)
    ->  get(E, subject, title(Id, Old)),
        get(E, line, Title),
        send(Texts, close_title),
        session_doc(Doc),
        (   Title \== Old,
            doc_node(Doc, Id, node(_, K, _, S, _, _))
        ->  session_end_edit,
            session_edit(Id, K, Title, S),
            session_end_edit,
            (   get(F?canvas, selection, node(Id))
            ->  get(F, title_item, TI),
                send(TI, selection, Title)
            ;   true
            )
        ;   true
        )
    ;   true
    ).

edit_title(F, Id:int) :->
    "Double-click in the header of a box"::
    send(F, select, node(Id)),
    session_doc(Doc),
    title(Doc, Id, T),
    send(F?texts, edit_title, Id, T),
    send(F, report, status, 'Write the title; Return accepts, Escape cancels').

title_written(F, Text:prolog) :->
    (   Text == cancelled
    ->  ignore(send(F?texts, close_title))
    ;   send(F, commit)
    ),
    send(F, report, status, '').

take_note(F) :->
    "The note being written under the header of a box, if there is one"::
    get(F, texts, Texts),
    ( get(Texts, note_editor, E)
    -> get(E, ident, Id),
       get(E, old, Old),
       get(E, note_text, Note),
       send(Texts, close_note),
       ( Note \== Old
       -> get(Texts, caret_place, Place),
          session_end_edit,
          ignore(session_do(note(Id, Note), _)),
          send(Texts, put_caret, Place)
       ; true
       )
    ; true
    ).

note_written(F, Id:int, Text:prolog) :->
    ( get(F?texts, note_editor, E),
      get(E, ident, Id)
    -> ( Text == cancelled
       -> send(F?texts, close_note)
       ; send(F, commit)
       ),
       send(F, report, status, '')
    ; true
    ).

toggle_note(F, Id:int) :->
    ( get(F?texts, note_editor, E),
      get(E, ident, Id)
    -> send(F, take_note),
       send(F, report, status, '')
    ; send(F, edit_note, Id)
    ).

edit_selected_note(F) :->
    ( get(F?texts, note_editor, _)
    -> send(F, take_note),
       send(F, report, status, '')
    ; get(F?canvas, selection, node(Id))
    -> send(F, edit_note, Id)
    ; send(F, report, status, 'Select an idea first')
    ).

edit_note(F, Id:int) :->
    "Open the note of an idea under its header"::
    send(F, select, node(Id)),
    session_doc(Doc),
    ( node_note(Doc, Id, Note) -> true ; Note = "" ),
    send(F?texts, edit_note, Id, Note),
    send(F, report, status,
         'Note, not printed in the article. Click elsewhere or Ctrl+Return to keep it; Escape cancels').

list_choice(F, What:prolog) :->
    "From a list opened with open_list"::
    (   What = connect(A, B, Target)
    ->  send(F, connect_with_ref, A, B, Target)
    ;   What = kind(Id, Kind)
    ->  send(F, change_kind, Id, Kind)
    ; What = note(Id)
    -> send(F, edit_note, Id)
    ;   What = reread(Id)
    ->  send(F, reread, Id)
    ;   What = accept(Id)
    ->  send(F, accept, Id)
    ;   What = put_back(Id)
    ->  send(F, put_back, Id)
    ;   What = ai(Id, Command)
    ->  send(F, ask, Id, Command)
    ;   What == stop_ai,
        send(F, stop_ai)
    ).

choose_kind(F, Panel:{canvas,texts}, Id:int) :->
    "Right click on a node or on a box: list of the kinds and other commands"::
    send(F, select, node(Id)),
    session_doc(Doc),
    doc_node(Doc, Id, node(_, Kind, _, _, _, _)),
    findall(choice(Name, kind(Id, K), 0), kind_name(K, Name), Kinds),
    Note = [choice("Note...", note(Id), 0)],
    session_marks(Marks),
    findall(choice("Transition read again", reread(Id), 0),
            memberchk(Id, Marks), Marked),
    ai_choices(Id, AI),
    append([Kinds, Note, Marked, AI], Choices),
    get(F, member, Panel, P),
    send(P, open_list, Id, Choices),
    get(P, target_list, L),
    once(nth0(I, Choices, choice(_, kind(Id, Kind), _))),
    send(L, go, I),
    send(F, report, status, 'Choose the kind, or another command; Escape cancels').

                /*******************************
                *         AI PROPOSALS         *
                *******************************/

ask_ai(F) :->
    "List of the questions about the selected idea"::
    get(F, canvas, P),
    (   get(P, selection, node(Id))
    ->  ai_choices(Id, Choices),
        send(P, reveal, Id),
        send(P, open_list, Id, Choices),
        send(F, report, status, 'Choose a question; Escape cancels')
    ;   get(P, selection, edge(_, _))
    ->  send(F, explain_arrows)
    ;   send(F, report, status, 'Select an idea first')
    ).

create_abstract(F) :->
    send(F, ask, 0, abstract).

create_conclusions(F) :->
    send(F, ask, 0, conclusions).

find_gaps(F) :->
    send(F, ask, 0, gaps).

check_message(F) :->
    send(F, ask, 0, message).

explain_arrows(F) :->
    "The selected arrow or, with none selected, all those without a reason"::
    send(F, commit),
    session_end_edit,
    session_doc(Doc),
    Doc = doc(_, As, _),
    config(ai, model, Model),
    (   get(F?canvas, selection, edge(A-B, Style))
    ->  include(is_arrow(A-B, Style), As, Arrows),
        ( arrow_why(Doc, A-B, Style, why(_, author)) -> Mine = true ; Mine = false )
    ;   findall(arrow(A, B, S, L), ( member(arrow(A, B, S, L), As),
                                     \+ arrow_why(Doc, A-B, S, _) ), Arrows),
        Mine = false
    ),
    (   ai_job(_)
    ->  send(F, report, warning, 'AI: one question at a time. AI > Stop the answer ends the last one')
    ;   Mine == true
    ->  send(F, report, warning, 'This reason is yours, or accepted by you: the AI does not replace it')
    ;   Arrows == []
    ->  send(F, report, status, 'Every arrow has a reason already')
    ;   Model == none
    ->  send(F, report, progress, 'Asking Ollama for its models ...'),
        thread_create(models_in_background(F, arrows), _, [detached(true)])
    ;   session_article(article(Title, _, _, _)),
        doc_without_links(Doc, PlainDoc),
        findall(Arrow-Q, ( member(Arrow, Arrows), ai_why_question(PlainDoc, Title, Arrow, Q) ), Questions),
        length(Questions, Total),
        flag(lc_ai_job, N, N+1),
        assertz(ai_job(N)),
        send(F, slot, whys, 0/Total-[]),
        why_progress(0, Total, What),
        send(F, question_sent, Model, What),
        thread_create(whys_in_background(F, N, Model, Questions), _, [detached(true)])
    ).

why_found(F, Arrow:prolog, Answer:prolog) :->
    get(F, whys, Done0/Total-Whys),
    Done is Done0+1,
    arrow(A, B, Style, _) = Arrow,
    (   Answer = why(Text, By)
    ->  Whys1 = [why(A-B, Style, Text, By)|Whys]
    ;   Whys1 = Whys                        % not in the form asked for
    ),
    send(F, slot, whys, Done/Total-Whys1),
    get(F, ai_question, Model-_-Start),
    why_progress(Done, Total, What),
    send(F, slot, ai_question, Model-What-Start).

whys_done(F, Error:prolog) :->
    "Add what has arrived, as one Undo step, also after Stop or an error"::
    get(F, whys, _/Total-Whys0),
    send(F, slot, whys, none),
    send(F, forget_question),
    get(F, find_position, Position),
    send(F, commit),
    session_end_edit,
    session_doc(Doc),
    exclude(written_meanwhile(Doc), Whys0, Whys),
    (   Whys == []
    ->  (   Error == none
        ->  send(F?ai_bar, tell, failed, 'AI: no reason found')
        ;   Error == stopped
        ->  send(F?ai_bar, close), send(F, report, status, 'AI: stopped')
        ;   report_ai_error(F, Error)
        )
    ;   session_do(whys(Whys), _),
        ( Position = At-text-C -> send(F, show_hit, hit(At, text, C, C)) ; true ),
        include(is_doubt, Whys, Doubts),
        length(Whys, NW), length(Doubts, ND), NC is NW-ND, Missing is Total-NW,
        ( Missing > 0 -> format(string(Left), ", ~d not answered", [Missing]) ; Left = "" ),
        (   ( Error == none ; Error == stopped )
        ->  End = ""
        ;   ( ai_error(Error, E) -> true ; one_line_message(Error, E) ),
            format(string(End), ". ~w", [E])
        ),
        format(string(Msg), "AI answer ready: ~d arrows explained, ~d doubtful~w. See the list with Shift+F4~w",
               [NC, ND, Left, End]),
        ( Error == none -> State = ready ; Error == stopped -> State = ready ; State = failed ),
        Whys = [why(A-_, _, _, _)|_],
        send(F?ai_bar, tell, State, Msg, A-none)
    ).

accept_whys(F) :->
    "The reasons of the AI, without the doubts, become the author's"::
    session_doc(Doc),
    findall(why(E, S, T, author), arrow_why(Doc, E, S, why(T, ai)), Whys),
    (   Whys == []
    ->  send(F, report, status, 'There are no reasons of the AI to accept')
    ;   send(F, commit),
        session_end_edit,
        session_do(whys(Whys), _),
        length(Whys, N),
        send(F, report, status, 'Reasons accepted: %d', N)
    ).

accept_why(F, A:int, B:int, Style:name) :->
    session_doc(Doc),
    (   arrow_why(Doc, A-B, Style, why(T, ai))
    ->  send(F, commit),
        session_end_edit,
        session_do(whys([why(A-B, Style, T, author)]), _),
        send(F, show_only, edge(A-B, Style)),
        send(F, report, status, 'Reason accepted')
    ;   send(F, report, status, 'This arrow has no reason of the AI to accept')
    ).

accept_selected(F) :->
    (   get(F?canvas, selection, node(Id))
    ->  send(F, accept, Id)
    ;   get(F?canvas, selection, edge(A-B, Style))
    ->  send(F, accept_why, A, B, Style)
    ;   send(F, report, status, 'Select a proposal first')
    ).

accept(F, Id:int) :->
    "The proposal, or the new passage, becomes part of the article"::
    send(F, commit),
    session_end_edit,
    (   session_accept(Id)
    ->  ( get(F?ai_bar, target, Id-_) -> send(F?ai_bar, close) ; true ),
        send(F, report_order, 'Accepted: now it is part of the article')
    ;   send(F, report, status, 'This idea is not a proposal')
    ).

put_back(F, Id:int) :->
    "Refuse what the AI has rewritten in an idea"::
    send(F, commit),
    session_end_edit,
    (   session_do(put_back(Id), ok)
    ->  send(F, show_only, node(Id)),
        send(F, report, status, 'The text is as it was before')
    ;   true
    ).

choose_model(F) :->
    "Ask Ollama for its models, then open the dialog"::
    send(F, report, progress, 'Asking Ollama for its models ...'),
    thread_create(models_in_background(F, none), _, [detached(true)]).

models_known(F, Models:prolog, Next:prolog) :->
    "Next is ask(Id, Command) if a question was waiting for the model"::
    ( Models == []
    -> send(F, report, warning, 'AI: Ollama has no model that can write text')
    ; send(F, report, status, ''),
        ( get(F, hypered, model_dialog, Old) -> send(Old, destroy) ; true ),
        new(D, lc_model_dialog(F, Models, Next)),
        send(D, open_centered, F?area?center)
    ).

model_chosen(F, Model:name, Next:prolog) :->
    (   config(ai, model, Model)
    ->  true
    ;   catch(config_write(ai, model, Model), E, true),
        (   var(E) -> true ; send(F, report_error, 'logicalcompose.ini not changed', E) )
    ),
    send(F, report, status, 'Model for the AI: %s', Model),
    (   Next = ask(Id, Command) -> send(F, ask, Id, Command)
    ;   Next == arrows          -> send(F, explain_arrows)
    ;   true
    ).

ask(F, Id:int, Command:name) :->
    "Ask in a thread; the answer becomes a proposal. Id is 0 for the whole article"::
    send(F, commit),
    session_end_edit,
    config(ai, model, Model),
    session_doc(Doc),
    (   ai_job(_)
    ->  send(F, report, warning, 'AI: one question at a time. AI > Stop the answer ends the last one')
    ;   Id \== 0, \+ doc_node(Doc, Id, _)
    ->  send(F, report, warning, 'AI: the idea is no longer there')
    ;   Model == none
    ->  send(F, report, progress, 'Asking Ollama for its models ...'),
        thread_create(models_in_background(F, ask(Id, Command)), _, [detached(true)])
    ;   ai_article_command(Command, What)
    ->  session_article(article(Title, _, _, _)),
        session_article_doc(Article),
        (   ( ai_article_question(Command, Article, Title, Question)
            ; doc_order(Doc, Shown),
              doc_without_links(Article, PlainArticle),
              ai_review_question(Command, PlainArticle, Shown, Title, Question)
            )
        ->  send(F, send_question, 0, Command-none, Model, Question, What)
        ;   send(F, report, warning, 'AI: the article has no text yet')
        )
    ;   in_place(Command), session_passages(Id, _)
    ->  send(F, report, warning,
             'AI: this idea already has a new text in grey. Accept it, or put the original back')
    ;   Command == smooth, \+ to_smooth(Doc, Id, _)
    ->  send(F, report, warning,
             'AI: nothing to smooth here. The idea must be one to read again, and begin with a sentence')
    ;   Command == evidence, no_abstracts(Why)
    ->  send(F, report, warning, 'AI: %s', Why)
    ;   Command == citations,
        without_proposals(citations, Doc, Id, CitDoc0),
        doc_without_links(CitDoc0, CitDoc),
        no_citation_sources(CitDoc, Id, Why)
    ->  send(F, report, warning, 'AI: %s', Why)
    ;   Command == matrix, no_matrix_table(Doc, Id, Why)
    ->  send(F, report, warning, 'AI: %s', Why)
    ;   session_article(article(Title, _, _, _)),
        without_proposals(Command, Doc, Id, Doc1),
        doc_without_links(Doc1, PlainDoc),
        (   Command == rewrite
        ->  place_to_rewrite(F, Doc, Id, Place),
            Place = place(_, Old), without_links(Old, Plain), About = passage(Plain)
        ;   Command == evidence
        ->  Place = none,
            session_bib(Bib), bib_abstracts(Bib, Pairs), About = abstracts(Pairs)
        ;   Command == citations
        ->  Place = none,
            session_bib(Bib),
            block_cited_keys(PlainDoc, Id, CKeys),
            block_plain_text(PlainDoc, Id, CContext),
            bib_sources(Bib, CKeys, CContext, CitSources),
            About = sources(CitSources)
        ;   Command == matrix
        ->  Place = none,
            doc_order(Doc, Shown),
            ( session_bib(Bib), exists_file(Bib), block_cited_keys(PlainDoc, Id, TKeys), TKeys \== []
            -> block_plain_text(PlainDoc, Id, TContext),
                bib_sources(Bib, TKeys, TContext, MSources)
            ; MSources = []
            ),
            About = matrix(Shown, MSources)
        ;   Command == smooth
        ->  to_smooth(Doc, Id, Place),
            Place = place(_, Old), without_links(Old, Plain), About = passage(Plain)
        ;   Command == unblock
        ->  doc_node(Doc, Id, node(_, _, _, Text0, _, _)),
            Place = place(questions, Text0), About = none
        ;   Place = none, About = none
        ),
        ai_question(Command, PlainDoc, Title, Id, About, Question),
        title(Doc, Id, T),
        ai_command(Command, MenuText, _),
        string_concat("AI: ", Name, MenuText),
        format(string(What), "~w, about \"~w\"", [Name, T]),
        send(F, send_question, Id, Command-Place, Model, Question, What)
    ).

send_question(F, Id:int, Command:prolog, Model:name, Question:prolog, What:prolog) :->
    flag(lc_ai_job, N, N+1),
    assertz(ai_job(N)),
    send(F, question_sent, Model, What),
    thread_create(ask_in_background(F, N, Id, Command, Model, Question), _, [detached(true)]).

question_sent(F, Model:name, What:string) :->
    "Say so, count the seconds and change the pointer: the program goes on working"::
    get(What, value, W),
    get_time(Now),
    send(F, slot, ai_question, Model-W-Now),
    flag(lc_ai_words, _, 0),
    send(F, busy_cursor, progress),
    new(T, timer(1, message(F, tell_waiting))),
    send(F, slot, ai_timer, T),
    send(F, tell_waiting),
    send(T, start).

tell_waiting(F) :->
    get(F, ai_question, Model-What-Start),
    get_time(Now),
    Seconds is round(Now-Start),
    flag(lc_ai_words, Words, Words),
    (   Words =< 1                          % 1: it has been asked for the first
    ->  format(string(S), "Request sent to ~w: ~w. Waiting for its first words, ~d s",
               [Model, What, Seconds])
    ;   format(string(S), "~w is answering: ~w. ~d s", [Model, What, Seconds])
    ),
    send(F?ai_bar, tell, working, S).

forget_question(F) :->
    "Answered, stopped, or about a project that is no longer open"::
    retractall(ai_job(_)),
    send(F, slot, whys, none),
    (   get(F, ai_timer, T), T \== @nil
    ->  send(T, stop),
        send(F, slot, ai_timer, @nil),
        send(F, busy_cursor, @nil)
    ;   true
    ).

show_answer(F) :->
    "Go to what the AI has written; it never moves the text by itself"::
    get(F, ai_bar, D),
    get(D, target, Target),
    send(D, close),
    send(F, commit),
    session_doc(Doc),
    (   Target = Id-Place, doc_node(Doc, Id, node(_, _, _, Text, _, _))
    ->  (   integer(Place), string_length(Text, L), Place =< L
        ->  send(F, show_hit, hit(Id, text, Place, Place))
        ;   send(F, select, node(Id)),
            send(F?texts, show_box, Id, near)
        ),
        send(F?canvas, reveal, Id)
    ;   send(F, report, status, 'AI: the answer is no longer there')
    ).

stop_ai(F) :->
    (   ai_job(_), get(F, whys, _/_-_)
    ->  send(F, whys_done, stopped)
    ;   ai_job(_)
    ->  send(F, forget_question),
        send(F?ai_bar, close),
        send(F, report, status, 'AI: stopped')
    ;   send(F, report, status, 'AI: there is no question to stop')
    ).

answered(F, Id:int, Question:prolog, Result:prolog) :->
    "Add the answer, without moving what the user sees or the cursor"::
    send(F, forget_question),
    get(F, find_position, Position),
    send(F, commit),
    session_end_edit,
    session_doc(Doc),
    (   Result = error(E)
    ->  report_ai_error(F, E)
    ;   Id \== 0, \+ doc_node(Doc, Id, _)
    ->  send(F?ai_bar, tell, failed, 'AI: answer discarded, the idea is no longer there')
    ;   Result = nothing(Msg)
    ->  send(F?ai_bar, tell, failed, Msg)
    ;   Result = passage(New, Changes)
    ->  Question = _-Place,
        send(F, new_passage, Id, Place, New, Changes, Position)
    ;   (   Result = article(Items0, Note), Then = "Right-click it to accept it"
        ;   Result = review(T, S, Note), Items0 = [item(text, T, S)],
            Then = "Delete it when you have read it"
        )
    ->  article_places(Doc, Items0, Items),
        session_do(propose_all(Items), ok(New)),
        ( Position = At-text-C -> send(F, show_hit, hit(At, text, C, C)) ; true ),
        Items = [item(_, Title, _, _)|_],
        ( Note == "" -> Check = "" ; string_concat(". Check: ", Note, Check) ),
        format(string(Msg), "AI answer ready: \"~w\", in grey, not part of the article. \c
                             ~w~w", [Title, Then, Check]),
        send(F?ai_bar, tell, ready, Msg, New-none)
    ;   (   Result = proposal(Title, Text, Note0)
        ->  string_concat(". ", Note0, Note)
        ;   Result = proposal(Title, Text), Note = ""
        ),
        Question = Command-_,
        ai_command(Command, _, Label),
        free_place(Doc, Id, Pos),
        session_do(propose(Id, Label, Title, Text, Pos), ok(New)),
        (   Position = At-text-C
        ->  send(F, show_hit, hit(At, text, C, C))
        ;   true
        ),
        format(string(Msg), "AI answer ready: \"~w\", in grey, not part of the article. \c
                             Check it; right-click it to accept it~w", [Title, Note]),
        send(F?ai_bar, tell, ready, Msg, New-none)
    ).

new_passage(F, Id:int, Place:prolog, New0:prolog, Changes:prolog, Position:prolog) :->
    "In the place of the old one if it is still there, else at the end"::
    session_doc(Doc),
    doc_node(Doc, Id, node(_, _, _, Text, _, _)),
    Place = place(S0, Old),
    string_length(Old, L0),
    (   integer(S0),
        (   sub_string(Text, S0, L0, _, Old) -> S = S0
        ;   once(sub_string(Text, S, L0, _, Old))
        )
    ->  L = L0, New = New0, Where = "the grey text is in the place of the old one"
    ;   string_length(Text, S), L = 0,
        ( S =:= 0 -> New = New0 ; string_concat("\n\n", New0, New) ),
        (   S0 == questions
        ->  Where = "questions and openings to complete are at the end, in grey, as comments"
        ;   S0 == end
        ->  Where = "the new text is at the end, in grey"
        ;   Where = "the selected text has changed: the new one is at the end, in grey"
        )
    ),
    session_do(rewrite(Id, S, L, New), ok),
    (   Position = At-text-C
    ->  ( At == Id, C > S -> C1 = S ; C1 = C ),
        send(F, show_hit, hit(At, text, C1, C1))
    ;   true
    ),
    (   Changes == ""
    ->  format(string(Msg), "AI answer ready: ~w, and not yet in the article. \c
                             Right-click to accept it or to put the original back", [Where])
    ;   format(string(Msg), "AI answer ready: ~w. Check what changed: ~w", [Where, Changes])
    ),
    send(F?ai_bar, tell, ready, Msg, Id-S).

change_kind(F, Id:int, Kind:name) :->
    send(F, commit),
    session_end_edit,
    session_doc(Doc),
    doc_node(Doc, Id, node(_, _, T, S, _, _)),
    session_edit(Id, Kind, T, S),
    session_end_edit,
    send(F, show_only, node(Id)),
    send(F, report_kind, Id).

fill_kinds(F, P:popup) :->
    "When the submenu opens: the kinds, with the present one marked"::
    send(P, clear),
    send(P, multiple_selection, @on),       % shows the mark
    get(F?canvas, selection, Sel),
    (   Sel = node(Id), session_doc(Doc), doc_node(Doc, Id, node(_, Now, _, _, _, _))
    ->  Active = @on
    ;   Active = @off, Now = none
    ),
    forall(kind_name(Kind, Name),
           ( send(P, append, new(MI, menu_item(Kind, @default, Name))),
             send(MI, active, Active),
             ( Kind == Now -> send(MI, selected, @on) ; true ) )).

selected_kind(F, Kind:name) :->
    "From the submenu"::
    (   get(F?canvas, selection, node(Id))
    ->  send(F, change_kind, Id, Kind)
    ;   send(F, report, status, 'Select an idea first')
    ).

kind_chosen(F) :->
    "From the menu above the text boxes"::
    session_end_edit,                       % an Undo step of its own
    send(F, commit),
    session_end_edit,
    (   get(F?canvas, selection, node(Id))
    ->  send(F, report_kind, Id)
    ;   true
    ).

reread_selected(F) :->
    (   get(F?canvas, selection, node(Id))
    ->  send(F, reread, Id)
    ;   send(F, report, status, 'Select an idea first')
    ).

reread_all(F) :->
    send(F, reread, all).

reread(F, Which:'int|name') :->
    "The user has read a paragraph after what now comes before it"::
    send(F, commit),
    session_marks(Marks),
    (   ( Which == all, Marks \== [] ; memberchk(Which, Marks) )
    ->  session_reread(Which),
        session_marks(Left),
        length(Left, N),
        send(F, report, status, 'Transitions still to read again: %d', N)
    ;   send(F, report, status, 'No transition to read again here')
    ).

report_order(F, What:name) :->
    "After a change of the order: how many transitions to read again"::
    session_marks(Marks),
    length(Marks, N),
    (   N =:= 0
    ->  send(F, report, status, What)
    ;   send(F, report, status,
             '%s. Coloured texts follow something else now: %d to read again', What, N)
    ).

report_kind(F, Id:int) :->
    session_doc(Doc),
    doc_node(Doc, Id, node(_, Kind, T, _, _, _)),
    kind_name(Kind, Name),
    (   Kind == abstract
    ->  send(F, report, status,
             'Abstract. The texts and sub-sections below it, up to the next section, belong to it')
    ;   node_float(Doc, Id, _, Label)
    ->  send(F, report, status,
             '%s. The title is the caption; refer to it with %sref{%s}', Name, '\\', Label)
    ;   Kind == equation, own_label(Doc, Id, Label)
    ->  send(F, report, status,
             'Equation. Write only the formula; refer to it with %seqref{%s}', '\\', Label)
    ;   Kind == equation
    ->  send(F, report, status,
             'The text of "%s" has its own label or maths signs: these are exported as they are', T)
    ;   float_kind(Kind)
    ->  send(F, report, warning,
             'The text of "%s" already has a figure or a table: it is exported as it is, without a new caption', T)
    ;   doc_label(Doc, Id, Label),
        label_users(Doc, Label, Users),
        doc_refs(Doc, _, Problems),
        memberchk(undefined(_, Label), Problems)
    ->  length(Users, N),
        send(F, report, warning,
             '"%s" no longer has a label: %d ideas still refer to %s', T, N, Label)
    ;   send(F, report, status, '"%s": %s', T, Name)
    ).

show_selection(F) :->
    "Fill the fields from the selected node"::
    get(F, title_item, TI), get(F, kind_menu, KM),
    get(F, canvas, P),
    get(P, selection, Sel),
    (   Sel = node(Id),
        session_doc(Doc),
        doc_node(Doc, Id, node(Id, K, T, _, _, _))
    ->  Active = @on
    ;   Active = @off, K = text, T = ""
    ),
    send(TI, selection, T),
    send(KM, selection, K),
    send(TI, active, Active),
    send(KM, active, Active),
    (   Sel = edge(_, Style) -> true ; get(F, arrow_style, Style) ),
    get(F, tool_bar, TB),
    show_state(TB, toggle_style, Style),
    get(F, texts, Texts),
    send(Texts, mark, Sel).

select(F, Sel:prolog) :->
    send(F, commit),
    session_end_edit,
    send(F, show_only, Sel),
    (   send(F, report_refs) -> true ; send(F, report, status, '') ).

show_only(F, Sel:prolog) :->
    "Change the selection without reading the fields, which may be stale"::
    get(F, canvas, P),
    send(P, select, Sel),
    send(F, show_selection).

box_clicked(F, Id:int) :->
    "Click in a box: select the node and leave the caret where it is"::
    get(F, canvas, P),
    (   get(P, selection, node(Id))
    ->  true
    ;   send(F, select, node(Id))
    ),
    send(P, reveal, Id).

go_to_box(F, Id:int) :->
    "Double-click on a node: its text box goes to the top, ready to write, and what
     is linked to the node is highlighted"::
    send(F, select, node(Id)),
    get(F, texts, Texts),
    send(Texts, show_box, Id, top),
    (   get(Texts, mode, edit)
    ->  get(Texts, box, Id, B),
        send(F, keyboard_focus, Texts),
        get(B, member, body, E),
        send(Texts, keyboard_focus, E)
    ;   true
    ),
    ( get(F?canvas, show_links, @off) -> send(F, toggle_links) ; true ).

toggle_links(F) :->
    "Until no idea is selected; meanwhile it follows the selected one"::
    get(F, canvas, P),
    (   get(P, selection, node(Id))
    ->  get(P?show_links, negate, Show),
        send(P, show_links, Show),
        (   Show == @on
        ->  links(P, Id, _, _, Before, After),
            length(Before, NB), length(After, NA),
            session_doc(Doc), title(Doc, Id, T),
            send(F, report, status,
                 'Linked to "%s": %d with an arrow to it, %d from it. Click an empty area to end', T, NB, NA)
        ;   send(F, report, status, '')
        )
    ;   send(F, report, status, 'Select an idea first')
    ).

select_none(F) :->
    send(F, select, none).

select_edge(F, A:int, B:int, Style:name) :->
    send(F, select, edge(A-B, Style)),
    send(F, report, status,
         'Arrow selected. Double-click: label and reason. Ctrl+D: solid or dotted').

%   --- actions ---

undo(F) :->
    send(F, commit),
    (   session_undo
    ->  send(F, show_only, none),
        send(F, report, status, 'Last change undone')
    ;   send(F, report, status, 'Nothing to undo')
    ).

redo(F) :->
    send(F, commit),
    (   session_redo
    ->  send(F, show_only, none),
        send(F, report, status, 'Change made again')
    ;   send(F, report, status, 'Nothing to redo')
    ).

new_node(F) :->
    "New idea below all the others"::
    send(F, new_below, text).

new_equation(F) :->
    send(F, new_below, equation).

new_figure(F) :->
    "Choose an image: for the selected figure or, if there is none, a new one"::
    image_extensions(Exts),
    (   ask_file(F, open_file, 'Images', Exts, File)
    ->  send(F, insert_image, File)
    ;   true
    ).

insert_image(F, File0:name) :->
    send(F, commit),
    absolute_file_name(File0, File),
    ( session_file(Project) -> true ; Project = none ),
    (   get(F, selected_kind, figure, Id),
        session_doc(Doc),
        doc_node(Doc, Id, node(_, _, Title, Text0, _, _)),
        image_text(File, Project, Text0, Result)
    ->  true
    ;   Id = new,
        image_text(File, Project, "", Result)
    ),
    (   Result = problem(Message)
    ->  send(F, report, error, '%s', Message)
    ;   Result = text(Text),
        Id == new
    ->  image_title(File, NewTitle),
        send(F, insert_float, figure, NewTitle, Text)
    ;   Result = text(Text),
        session_do(replace([Id-(Title-Text)]), ok),
        send(F, go_to_box, Id),
        send(F, report, status, 'Another image in the selected figure')
    ).

new_table(F) :->
    "Ask for the rows and columns, in a window"::
    send(F, commit),
    ( get(F, hypered, table_dialog, D)
    -> send(D?frame, expose)
    ; new(D, lc_table_dialog(F)),
        send(D, open_centered, F?area?center)
    ).

insert_table(F, Text:prolog) :->
    "In the selected table, if it is empty; else a new one"::
    send(F, commit),
    (   get(F, selected_kind, table, Id),
        session_doc(Doc),
        doc_node(Doc, Id, node(_, _, Title, Text0, _, _)),
        normalize_space(string(""), Text0)
    ->  session_do(replace([Id-(Title-Text)]), ok),
        send(F, go_to_box, Id)
    ;   send(F, insert_float, table, "New table", Text)
    ).

selected_kind(F, Kind:name, Id:int) :<-
    "The selected node, if it is of this kind"::
    get(F?canvas, selection, node(Id)),
    session_doc(Doc),
    doc_node(Doc, Id, node(_, Kind, _, _, _, _)).

insert_float(F, Kind:name, Title:prolog, Text:prolog) :->
    get(F, y_below, Y),
    session_do(add(Kind, Title, Text, 40-Y), ok(Id)),
    send(F, write_title, Id).

new_below(F, Kind:name) :->
    get(F, y_below, Y),
    send(F, create_node, 40, Y, Kind).

y_below(_F, Y:int) :<-
    "Below all the nodes"::
    session_doc(doc(Ns, _, _)),
    findall(Y1, ( member(node(_,_,_,_,_,Y0), Ns), Y1 is Y0+70 ), Ys),
    max_list([20|Ys], Y).

new_abstract(F) :->
    "Go to the abstract; if there is none, add it above all the others"::
    send(F, commit),
    session_doc(Doc),
    Doc = doc(Ns, _, _),
    doc_order(Doc, Ids),
    (   member(Id, Ids),
        doc_node(Doc, Id, node(_, abstract, _, _, _, _))
    ->  true
    ;   findall(Yn, ( member(node(_,_,_,_,_,Y0), Ns), Yn is Y0-70 ), Ys),
        min_list([20|Ys], Y1),
        session_do(add(abstract, "Abstract", 30-Y1), ok(Id))
    ),
    send(F, go_to_box, Id),
    get(F, canvas, P),
    get(P?bounding_box, y, Top),            % it may be above the part shown
    Y is min(0, Top-8),
    send(P, scroll_to, point(P?visible?x, Y)),
    send(F, report_kind, Id).

new_node_at(F, Pos:point) :->
    get(Pos, x, PX), get(Pos, y, PY),
    from_px(PX, X), from_px(PY, Y),
    send(F, create_node, X, Y).

create_node(F, X:int, Y:int, Kind0:[name]) :->
    (   Kind0 == @default -> Kind = text ; Kind = Kind0 ),
    ( Kind == equation -> Title = "New equation" ; Title = "New idea" ),
    send(F, commit),
    session_do(add(Kind, Title, X-Y), ok(Id)),
    send(F, write_title, Id).

write_title(F, Id:int) :->
    "Select a new node, ready to type its title"::
    send(F, show_only, node(Id)),
    session_doc(Doc),
    doc_node(Doc, Id, node(_, Kind, _, _, _, _)),
    ( Kind == text -> true ; send(F, report_kind, Id) ),
    get(F, title_item, TI),
    send(F, keyboard_focus, TI?window),
    send(TI?window, keyboard_focus, TI),
    send(TI, select_all).

node_dropped(F, N:lc_node, Alone:bool) :->
    "The contents of a section follow it, unless Alone is @on"::
    get(N, ident, Id),
    get(N?position, x, PX), get(N?position, y, PY),
    from_px(PX, X), from_px(PY, Y),
    send(F, commit),
    session_doc(Doc),
    doc_node(Doc, Id, node(Id, _, _, _, X0, Y0)),
    !,
    (   X-Y == X0-Y0
    ->  send(F, select, node(Id)),
        send(F?texts, show_box, Id, near)
    ;   doc_order(Doc, Before),
        (   Alone == @on -> Move = move(Id, X-Y) ; Move = move_block(Id, X-Y) ),
        session_do(Move, Result),
        send(F, show_only, node(Id)),          % if refused, it goes back
        send(F?texts, show_box, Id, near),
        (   Result == ok
        ->  session_doc(New),
            (   doc_order(New, Before)
            ->  send(F, report, status, 'Moved: the text order does not change')
            ;   send(F, report_order, 'Text reordered')
            )
        ;   send(F, refused, Result)
        )
    ).

box_dropped(F, B:lc_box) :->
    get(B, ident, Id),
    get(F, texts, Texts),
    get(Texts, drop_before, B, Before),
    send(F, commit),
    session_doc(Doc),
    session_do(reorder(Id, Before), Result),
    session_doc(New),
    (   New == Doc                             % refused or not moved: put it back
    ->  send(Texts, stack)
    ;   true
    ),
    get(Texts?visible, y, VY),                 % the drag can scroll above the first box
    ( VY < 0 -> send(Texts, scroll_to, point(Texts?visible?x, 0)) ; true ),
    send(F, show_only, node(Id)),
    send(F?canvas, reveal, Id),
    (   Result = constraint(_)
    ->  send(F, refused, Result)
    ;   New == Doc
    ->  send(F, report, status, '')
    ;   send(F, report_order, 'Text and graph reordered')
    ).

refused(F, Result:prolog) :->
    "Explain which arrow prevents the move"::
    Result = constraint(A-B),
    get(F, canvas, P),
    send(P, warn_path, [A,B]),
    session_doc(Doc),
    title(Doc, A, TA), title(Doc, B, TB),
    send(F, report, warning,
         'Move cancelled: "%s" must come before "%s"', TA, TB).

about(F) :->
    "Name, short description, author, citation and licence"::
    ( get(F, hypered, about_dialog, D)
    -> send(D?frame, expose)
    ; new(D, dialog('About LogicalCompose')),
        new(_, partof_hyper(F, D, about_dialog, main_window)),
        send(D, append, label(name, 'LogicalCompose', font(helvetica, bold, 16))),
        send(D, append, label(description, 'An editor for people who write articles in LaTeX and want to\n\
settle the logic before the prose: a graph of the ideas and the\n\
text of the article, kept in step.')),
        send(D, append, label(author, 'Author: Marco Falda')),
        send(D, append, label(cite, 'To cite: Marco Falda, "LogicalCompose: From a Graph of Ideas\n\
to an Article", arXiv:2612.46978, https://doi.org/10.48550/arXiv.2612.46978')),
        send(D, append, label(licence, 'Copyright (C) 2026 Marco Falda. Free software, without any\n\
warranty, under the GNU General Public License, version 3 only.')),
        send(D, append, button(close, message(D, destroy))),
        send(D, default_button, close),
        send(D, resize_message, @nil),
        send(D, transient_for, F),
        send(D, open_centered, F?area?center)
    ).

show_help(F) :->
    ( get(F, hypered, help_window, H)
    -> send(H, expose)
    ; panel_size(700, 640, Size),
        Size = size(W, _),
        px(150, KeyWidth), px(60, Margins),
        TableWidth is W-Margins,
        guide_html(TableWidth, KeyWidth, HTML),
        new(H, frame('LogicalCompose - Quick guide')),
        new(_, partof_hyper(F, H, help_window, main_window)),
        send(H, append, new(V, doc_window)),
        send(V, size, Size),
        send(V, background, white),
        send(V?parbox, alignment, left),
        new(Mode, doc_mode),
        send(Mode, alignment, left),
        send(V, show, HTML, Mode),
        send(H, transient_for, F),
        send(H, open)
    ).

pdf_view(F, V:lc_pdf_view) :<-
    get(F, hypered, pdf_window, H),
    get(H, member, pdf, V).

open_pdf_window(F) :->
    "Show the last PDF; open the window, if there is none"::
    last_pdf(Files, Dpi, Pages, _),
    ( get(F, pdf_view, V)
    -> ( get(V, files, Files) -> true ; send(V, show, Files, Dpi, Pages) )
    ; new(H, frame('LogicalCompose - PDF')),
        send(H, append, new(D, dialog)),
        send(D, append, label(hint, 'Double-click: go to that text. \
From a text to its place here: Ctrl+J.')),
        send(D, append, new(B, button(open, message(F, open_in_program))), right),
        send(B, label, 'Open with the PDF program'),
        send(new(lc_pdf_view(Files, Dpi, Pages)), below, D),
        new(_, partof_hyper(F, H, pdf_window, main_window)),
        send(H, open)
    ).

close_project_windows(F) :->
    "Dialogs and PDF of the project that is closing"::
    send(F, close_pdf_window),
    forall(( member(Role, [article_dialog, arrow_dialog]),
             get(F, hypered, Role, D) ),
           send(D, destroy)).

close_pdf_window(F) :->
    "The last PDF is of another article"::
    ( get(F, hypered, pdf_window, H) -> send(H, destroy) ; true ),
    forget_last_pdf.

open_in_program(F) :->
    get(F, tex_file, Tex),
    file_name_extension(Base, _, Tex),
    file_name_extension(Base, pdf, Pdf),
    open_pdf(Pdf).

show_in_pdf(F) :->
    "From the line with the cursor, or the selected node, to the PDF"::
    send(F, commit),
    session_doc(Doc),
    (   \+ last_pdf(_, _, _, _)
    ->  send(F, report, warning, 'Create the PDF first (F5)')
    ;   get(F, line_shown, line(Id, K)),
        doc_node(Doc, Id, node(_, _, _, Text, _, _))
    ->  last_pdf(Files, _, _, _),
        (   pdf_place(Files, Id, Text, K, Place)
        ->  send(F, open_pdf_window),
            get(F, pdf_view, V),
            send(V, show_place, Place),
            send(V?frame, expose),
            send(F, report, status, '')
        ;   send(F, report, warning,
                 'This idea is not in the last PDF: create it again (F5)')
        )
    ;   send(F, report, warning, 'Select an idea first')
    ).

line_shown(F, Line:prolog) :<-
    "line(Id, K) of the cursor; K is 0 if only the node is selected"::
    get(F, find_position, Position),
    (   Position = Id-text-C
    ->  get(F, focused_editor, E),
        get(E, line_number, C, K),
        Line = line(Id, K)
    ;   get(F?canvas, selection, node(Id)),
        Line = line(Id, 0)
    ).

pdf_clicked(F, Page:int, X:num, Y:num) :->
    "Double-click in the PDF: select the line of the text it comes from"::
    send(F, commit),
    last_pdf(Files, _, _, Doc0),
    session_doc(Doc),
    (   pdf_line(Files, Doc0, Page, X, Y, line(Id, K)),
        doc_node(Doc, Id, node(_, _, _, Text, _, _))
    ->  (   K > 0,
            line_range(Text, K, S, End)
        ->  send(F, show_hit, hit(Id, text, S, End))
        ;   send(F, go_to_box, Id)
        ),
        send(F, expose),
        send(F, report, status, '')
    ;   send(F, report, warning, 'This place of the PDF does not come from an idea')
    ).

show_latex(F) :->
    "The generated LaTeX, in a window that updates by itself"::
    send(F, commit),
    ( get(F, hypered, latex_window, L)
    -> send(L, expose)
    ; new(L, frame('LogicalCompose - LaTeX')),
        new(_, partof_hyper(F, L, latex_window, main_window)),
        send(L, append, new(_, lc_preview)),
        send(L, transient_for, F),
        send(L, open)
    ).

connect_nodes(F, A:int, B:int) :->
    send(F, commit),
    (   A == B
    ->  true
    ;   session_doc(Doc),
        missing_ref(Doc, A-B, _, To, Targets)
    ->  (   Targets = [Target]
        ->  send(F, connect_with_ref, A, B, Target)
        ;   findall(choice(Label, connect(A, B, T), 0),
                    ( member(T, Targets), target_label(T, Label) ),
                    Choices),
            get(F, canvas, P),
            send(P, open_list, To, Choices),
            send(F, report, status, 'Which one does the text refer to?')
        )
    ;   get(F, arrow_style, Style),
        session_do(connect(A-B, Style), Result),
        (   Result == ok
        ->  send(F, report, status, 'Arrow added')
        ;   Result == exists
        ->  send(F, report, status, 'The arrow already exists')
        ;   Result = cycle(Path),
            send(F, report_cycle, 'Arrow refused', Path)
        )
    ).

connect_with_ref(F, A:int, B:int, Target:prolog) :->
    "Write the reference in the text, and add the arrow if it is solid"::
    session_doc(Doc),
    missing_ref(Doc, A-B, From, To, _),
    add_ref(Doc, From, To, Target, Texts, Label),
    get(F, arrow_style, Style),
    session_do(connect(A-B, Style, Texts), Result),
    (   Result = cycle(Path)
    ->  send(F, report_cycle, 'Arrow refused', Path)
    ;   title(Doc, From, T),
        (   Target = unlabelled(_, _, false)
        ->  send(F, report, warning,
                 'Reference to %s added to "%s". Without a caption, its number is wrong',
                 Label, T)
        ;   send(F, report, status, 'Reference to %s added to "%s"', Label, T)
        )
    ).

report_cycle(F, What:name, Path:prolog) :->
    session_doc(Doc),
    get(F, canvas, P),
    send(P, warn_path, Path),
    maplist(title(Doc), Path, Ts),
    atomic_list_concat(Ts, ' -> ', Chain),
    send(F, report, warning, '%s: it would close a cycle with %s', What, Chain).

actual_size(F) :->
    send(F?canvas, actual_size).

zoom_in(F) :->
    send(F?canvas, zoom_centre, 1.25).

zoom_out(F) :->
    send(F?canvas, zoom_centre, 0.8).

fit_graph(F) :->
    send(F?canvas, fit).

toggle_refs(F) :->
    get(F, canvas, P),
    send(P, toggle_refs),
    (   get(P, show_refs, @on)
    ->  send(F, report, status, 'References between ideas: shown')
    ;   send(F, report, status, 'References between ideas: hidden')
    ).

explain_ref(F, A:int, B:int) :->
    session_doc(Doc),
    doc_refs(Doc, Refs, _),
    memberchk(ref(A, B, Labels), Refs),
    atomic_list_concat(Labels, ', ', Names),
    title(Doc, A, TA), title(Doc, B, TB),
    send(F, report, status,
         'From the text: "%s" refers to %s, which is in "%s"', TA, Names, TB).

report_refs(F) :->
    "Say which label is missing or repeated; fail if none is"::
    session_doc(Doc),
    ref_problems([Problem|_]),
    (   Problem = undefined(Id, L)
    ->  title(Doc, Id, T),
        send(F, report, warning, '"%s" refers to %s, but nothing has that label', T, L)
    ;   Problem = early(Id, L)
    ->  title(Doc, Id, T),
        send(F, report, warning,
             'In the figure "%s", %s comes before the caption: its number is wrong', T, L)
    ;   Problem = duplicate(Id, L),
        title(Doc, Id, T),
        send(F, report, warning, 'The label %s is defined more than once, the last time in "%s"', L, T)
    ).

toggle_view(F) :->
    "Text boxes: editable, or as LaTeX renders them"::
    send(F, commit),
    get(F, texts, Texts),
    (   get(Texts, mode, edit) -> Mode = view ; Mode = edit ),
    send(Texts, mode, Mode),
    send(F, show_selection),
    get(F, tool_bar, TB),
    show_state(TB, toggle_view, Mode),
    (   Mode == edit -> send(F, report, status, '') ; true ).

toggle_full(F) :->
    "Text box of the selected idea: as high as the panel, or as its text"::
    get(F, texts, Texts),
    (   \+ get(Texts, mode, edit)
    ->  send(F, report, status, 'Only while editing the texts: press F7')
    ;   get(F?canvas, selection, node(Id))
    ->  send(Texts, toggle_full, Id)
    ;   send(F, report, status, 'Select an idea first')
    ).

toggle_style(F) :->
    "Style of the selected arrow or, if none is selected, of the next ones"::
    get(F, canvas, P),
    get(P, selection, Sel),
    (   Sel = edge(A-B, Style0)
    ->  other_style(Style0, Style),
        session_doc(doc(_, As, _)),
        memberchk(arrow(A, B, Style0, Label), As),
        send(F, change_arrow, a(A, B, Style0), Style, Label, same)
    ;   get(F, arrow_style, Style0),
        other_style(Style0, Style),
        send(F, slot, arrow_style, Style),
        session_set_link_style(Style),
        send(F, show_selection),
        send(F, report, status, 'New arrows will be %s', Style)
    ).

edit_selected_arrow(F) :->
    (   get(F?canvas, selection, edge(A-B, Style))
    ->  send(F, edit_arrow, A, B, Style)
    ;   send(F, report, status, 'Select an arrow first')
    ).

edit_arrow(F, A:int, B:int, Style:name) :->
    "Its label and its reason, in a window"::
    send(F, select_edge, A, B, Style),
    Arrow = a(A, B, Style),
    ( get(F, hypered, arrow_dialog, Old),
        get(Old, arrow, Arrow)
    -> send(Old?frame, expose)
    ; ( get(F, hypered, arrow_dialog, Old1) -> send(Old1, destroy) ; true ),
        new(D, lc_arrow_dialog(F, Arrow)),
        send(D, open_centered, F?area?center)
    ).

arrow_written(F, Arrow:prolog, Text:prolog, Why:prolog) :->
    "A label from logicalcompose.ini also sets the style"::
    Arrow = a(A, B, Style0),
    session_doc(doc(_, As, _)),
    (   memberchk(arrow(A, B, Style0, Old), As)
    ->  (   Text \== Old, label_style(Text, Style1)
        ->  Style = Style1
        ;   Style = Style0
        ),
        send(F, change_arrow, Arrow, Style, Text, Why)
    ;   send(F, report, warning, 'This arrow is no longer there')
    ).

change_arrow(F, Arrow:prolog, Style:name, Label:prolog, Why:prolog) :->
    "If the new style is refused, change only the rest and say why. Why is why(Text, By) or same"::
    Arrow = a(A, B, Style0),
    send(F, commit),
    session_end_edit,
    session_do(change_arrow(A-B, Style0, Style, Label, Why), Result),
    (   Result == ok
    ->  send(F, show_only, edge(A-B, Style)),
        (   Style == Style0
        ->  send(F, report, status, 'Arrow changed')
        ;   send(F, report, status, 'The arrow is %s', Style)
        )
    ;   session_do(change_arrow(A-B, Style0, Style0, Label, Why), _),
        send(F, show_only, edge(A-B, Style0)),
        (   Result = cycle(Path)
        ->  send(F, report_cycle, 'The arrow stays dotted', Path)
        ;   send(F, report, warning,
                 'The arrow stays %s: there is already a %s one here', Style0, Style)
        )
    ).

%   What to say after drawing the arrows of the texts

links_drawn(doc(_, As0, _), Doc, What) :-
    Doc = doc(_, As, _),
    (   member(arrow(A, B, Style, Label), As), \+ memberchk(arrow(A, B, _, _), As0)
    ->  Done = "Arrow added"
    ;   member(arrow(A, B, Style, Label), As), \+ memberchk(arrow(A, B, Style, Label), As0)
    ->  Done = "Arrow changed"
    ;   member(arrow(A, B, Style, Label), As0), \+ memberchk(arrow(A, B, _, _), As)
    ->  Done = "Arrow deleted"
    ),
    ( Label == "" -> Says = "" ; format(string(Says), "\"~w\", ", [Label]) ),
    idea_name(Doc, A, TA), idea_name(Doc, B, TB),
    format(string(What), "~w: ~w~w, from \"~w\" to \"~w\"", [Done, Says, Style, TA, TB]).

write_links(F) :->
    "In the texts, all the arrows that are only in the graph"::
    send(F, commit),
    session_end_edit,
    session_doc(Doc0),
    session_do(write_links, ok),
    session_doc(Doc),
    get(F?canvas, selection, Sel),
    send(F, show_only, Sel),
    (   Doc == Doc0
    ->  send(F, report, status, 'There are no other arrows to write in the texts')
    ;   send(F, report, status, 'Arrows written at the end of the texts they go to')
    ).

target_label(label(L), L).
target_label(unlabelled(figure, _, _), "a figure without a label").
target_label(unlabelled(table, _, _), "a table without a label").


other_style(solid, dotted).
other_style(dotted, solid).


delete_selection(F) :->
    send(F, commit),
    get(F, canvas, P),
    get(P, selection, Sel),
    session_doc(doc(_, E0, _)),        % arrows
    (   Sel = node(Id), session_do(delete(Id), ok)
    ->  session_doc(doc(_, E1, _)),
        length(E0, N0), length(E1, N1), N is N0-N1,
        send(F, show_only, none),
        send(F, report, status, 'Idea deleted, with %d arrows', N)
    ;   Sel = edge(E, Style), session_do(disconnect(E, Style), ok)
    ->  send(F, show_only, none),
        send(F, report, status, 'Arrow deleted')
    ;   send(F, report, status, 'Select a node or an arrow first')
    ).

auto_layout(F) :->
    "Tidy the graph without changing the text order"::
    send(F, commit),
    get(F, canvas, P),
    get(P, node_sizes, Sizes),
    session_doc(Doc),
    catch(layout_positions(Doc, Sizes, Positions), Error, true),
    (   nonvar(Error)
    ->  send(F, report_error, 'No layout', Error)
    ;   session_do(arrange(Positions), ok)
    ->  send(P, scroll_to, point(0, 0)),
        send(F, report, status, 'Graph rearranged; the text order does not change')
    ;   send(F, report, error, 'No layout: it would change the text order')
    ).

%   --- files ---

ok_to_discard(F) :->
    send(F, commit),
    (   \+ session_dirty
    ->  true
    ;   send(@display, confirm, F, 'LogicalCompose',
             'There are unsaved changes. Discard them?')
    ).

quit(F) :->
    (   send(F, ok_to_discard)
    ->  send(F, destroy)
    ;   true
    ).

new_project(F) :->
    ( send(F, ok_to_discard)
    -> session_reset,
        send(F, forget_question), send(F?ai_bar, close),
        send(F, close_project_windows),
        send(F?canvas, slot, zoom, 1),
        send(F, show_only, none),
        send(F, report, status, 'New project')
    ; true
    ).

new_from_blueprint(F, File:name) :->
    "A new project with the ideas, the arrows and the notes of a blueprint"::
    (   send(F, ok_to_discard)
    ->  session_number(N0),
        send(F, load, File, @on),
        (   session_number(N0)              % not opened: the old project is still here
        ->  true
        ;   file_name_label(File, Label),
            send(F, report, status, 'New project from "%s": the notes say what each idea is for', Label)
        )
    ;   true
    ).

fill_blueprints(_F, P:popup) :->
    "When the submenu opens"::
    send(P, clear),
    blueprint_files(Files),
    (   Files == []
    ->  send(P, append, new(MI, menu_item(none, @default, 'No files in the folder blueprints'))),
        send(MI, active, @off)
    ;   forall(member(File, Files),
               ( file_name_label(File, Label),
                 send(P, append, menu_item(File, @default, Label)) ))
    ).

open_project(F) :->
    (   send(F, ok_to_discard),
        ask_file(F, open_file, File)
    ->  send(F, load_recent, File)
    ;   true
    ).

load_recent(F, File:name) :->
    "Open a project and put it first in the list of the recent ones"::
    send(F, load, File),
    (   session_file(Now), absolute_file_name(File, Now)
    ->  add_recent(File)
    ;   true
    ).

fill_recent(_F, P:popup) :->
    "When the submenu opens"::
    send(P, clear),
    recent_files(Files),
    (   Files == []
    ->  send(P, append, new(MI, menu_item(none, @default, 'No files yet'))),
        send(MI, active, @off)
    ;   forall(member(File, Files),
               ( prolog_to_os_filename(File, Label),
                 send(P, append, menu_item(File, @default, Label)) ))
    ).

open_recent(F, File:name) :->
    (   \+ exists_file(File)
    ->  forget_recent(File),
        send(F, report, warning, '%s is no longer there: taken off the list', File)
    ;   send(F, ok_to_discard)
    ->  send(F, load_recent, File)
    ;   true
    ).

%   The blueprints are the projects in the folder "blueprints" next to the program:
%   a file added there is in the menu, with "-" shown as a blank.

:- dynamic blueprint_folder/1.

:- use_module(lc_paths).
:- program_dir(Dir),
   directory_file_path(Dir, blueprints, Folder),
   retractall(blueprint_folder(_)),
   assertz(blueprint_folder(Folder)).

blueprint_files(Files) :-
    blueprint_folder(Folder),
    exists_directory(Folder),
    !,
    directory_files(Folder, Names0),
    findall(N, ( member(N, Names0), file_name_extension(_, lcp, N) ), Names1),
    msort(Names1, Names),
    maplist(directory_file_path(Folder), Names, Files).
blueprint_files([]).

file_name_label(File, Label) :-
    file_base_name(File, Base),
    file_name_extension(Name, _, Base),
    split_string(Name, "-", "", Words),
    atomic_list_concat(Words, ' ', Label).

%   On Windows the answer comes from another thread, which needs the XPCE
%   lock to deliver it; but this thread holds the lock while it waits, and
%   the program hangs (seen with SWI-Prolog 11.0.4). XPCE releases the lock
%   only during a call to Prolog: the timer makes a short one every quarter
%   of a second while the dialog is open.
ask_file(F, Which, File) :-
    ask_file(F, Which, 'LogicalCompose', lcp, File).

ask_file(F, Which, Kind, Ext, File) :-
    setup_call_cleanup(
        ( new(T, timer(0.25, message(@prolog, sleep, 0.01))), send(T, start) ),
        get(F, Which, chain(tuple(Kind, Ext)), File),
        ( send(T, stop), free(T) )).

load(F, File:name, Blueprint:[bool]) :->
    ( Blueprint == @on -> Load = session_load_blueprint(File) ; Load = session_load(File) ),
    catch(Load, Error, true),
    ( var(Error)
    -> send(F, forget_question), send(F?ai_bar, close),
        send(F, close_project_windows),
        send(F?canvas, slot, zoom, 1),
        send(F, show_only, none),
        send(F?canvas, scroll_to, point(0, 0)),
        ignore(send(F, report_refs))
    ; send(F, report_error, 'File not opened', Error)
    ).

%   --- references ---

choose_bibliography(F) :->
    "Choose the .bib file, which this program only reads"::
    (   ask_file(F, open_file, 'BibTeX', bib, File)
    ->  session_set_bib(File),
        send(F, check_references)
    ;   true
    ).

check_references(F) :->
    "Read the .bib file and say how it went"::
    session_bib(Bib),
    file_base_name(Bib, Name),
    catch(bib_refs(Bib, Refs, Problem), Error, true),
    (   nonvar(Error)
    ->  send(F, report_error, 'References not read', Error)
    ;   length(Refs, N),
        (   Problem == none
        ->  send(F, report, status, '%d references in %s', N, Name)
        ;   send(F, report, warning, '%d references in %s, but %s', N, Name, Problem)
        )
    ).

references(F, Context:prolog, Refs:prolog) :<-
    "References to suggest; fails, and says why, if there are none"::
    (   Context = ref(_)
    ->  session_doc(Doc),
        ref_targets(Doc, Refs)
    ;   Context \= cite(_)
    ->  session_variables(Refs)
    ;   session_bib(Bib),
        catch(bib_refs(Bib, Refs, _), Error, true),
        (   var(Error)
        ->  true
        ;   send(F, report_error, 'References not read', Error),
            fail
        )
    ).

report_error(F, What:name, Error:prolog) :->
    one_line_message(Error, S),
    send(F, report, error, '%s: %s', What, S).

one_line_message(Error, S) :-
    message_to_string(Error, S0),
    split_string(S0, "\n", " ", Ls),
    atomic_list_concat(Ls, ' ', S).

save(F) :->
    (   session_file(File)
    ->  send(F, save_to, File)
    ;   send(F, save_as)
    ).

save_as(F) :->
    ask_file(F, save_file, File0),
    (   file_name_extension(_, lcp, File0)
    ->  File = File0
    ;   atom_concat(File0, '.lcp', File)
    ),
    send(F, save_to, File).

save_package(F) :->
    "The article and all the files it needs, in a ZIP"::
    ask_file(F, save_file, 'ZIP', zip, File0),
    (   file_name_extension(_, zip, File0)
    ->  File = File0
    ;   atom_concat(File0, '.zip', File)
    ),
    send(F, package_to, File).

package_to(F, File:name) :->
    send(F, commit),
    catch(package(File, report(Names, Missing)), Error, true),
    (   nonvar(Error)
    ->  send(F, report_error, 'Package not made', Error)
    ;   Missing == []
    ->  length(Names, N),
        send(F, report, status, '%d files in %s', N, File)
    ;   atomic_list_concat(Missing, ', ', List),
        length(Missing, M),
        send(F, report, warning, 'Package made, but %d files were not found: %s', M, List)
    ).

save_to(F, File:name) :->
    send(F, commit),
    catch(session_save(File), Error, true),
    (   var(Error)
    ->  add_recent(File),
        send(F, report, status, 'Saved to %s', File)
    ;   send(F, report_error, 'Not saved', Error),
        fail
    ).

export(F) :->
    "Save and write the .tex next to the project"::
    send(F, save),
    get(F, tex_file, Tex),
    session_article_doc(Doc),
    (   session_bib(Bib) -> true ; Bib = none ),
    session_article(Article),
    session_variables(Variables),
    catch(export_tex(Doc, Bib, Article, Variables, Tex), Error, true),
    (   var(Error)
    ->  send(F, report, status, 'Created %s', Tex)
    ;   send(F, report_error, '.tex not created', Error),
        fail
    ).

export_turtle(F) :->
    "Save and write the graph as Turtle next to the project"::
    send(F, save),
    session_file(File),
    file_name_extension(Base, _, File),
    file_name_extension(Base, ttl, Turtle),
    session_article_doc(Doc),
    catch(export_turtle(Doc, Turtle), Error, true),
    (   var(Error)
    ->  send(F, report, status, 'Created %s', Turtle)
    ;   send(F, report_error, '.ttl not created', Error)
    ).

tex_file(_F, Tex:name) :<-
    session_file(File),
    file_name_extension(Base, _, File),
    file_name_extension(Base, tex, Tex).

recalculate(F, Then:[name]) :->
    "Run the R and Python code of the variables, in a thread; then, maybe, the PDF"::
    send(F, commit),
    session_end_edit,
    session_codes(Codes),
    (   Codes == []
    ->  send(F, report, status, 'No variable is computed with R or Python (F10)')
    ;   computing(_)
    ->  send(F, report, warning, 'Already calculating')
    ;   allowed(F, Codes)
    ->  code_folder(Folder),
        session_number(N),
        assertz(computing(N)),
        ( Then == @default -> After = none ; After = Then ),
        send(F, report, progress, 'Calculating ...'),
        thread_create(run_in_background(F, N, Codes, Folder, After), _, [detached(true)])
    ;   send(F, report, status, 'The code was not run')
    ).

calculated(F, N:int, Codes:prolog, Outcome:prolog, Then:name) :->
    retractall(computing(N)),
    (   session_number(N)
    ->  (   Outcome = results(Results)
        ->  session_set_results(Codes, Results, Failed),
            (   Failed = [Name-Why|_]
            ->  length(Failed, Count),
                first_line(Why, Line),
                send(F, report, warning, '%d not calculated. \\%s: %s', Count, Name, Line)
            ;   send(F, report, status, 'Values calculated')
            ),
            ( Then == pdf -> send(F, make_pdf) ; true )
        ;   Outcome = exception(E),
            send(F, report_error, 'Not calculated', E)
        )
    ;   true                                    % another project is open now
    ).

pdf(F) :->
    "Ask about values out of date, then compile"::
    send(F, commit),
    session_end_edit,
    session_stale(Stale),
    (   Stale == []
    ->  send(F, make_pdf)
    ;   new(D, lc_stale_dialog(F, Stale)),
        get(D, confirm_centered, F?area?center, Answer),
        send(D, destroy),
        (   Answer == now -> send(F, recalculate, pdf)
        ;   Answer == old -> send(F, make_pdf)
        ;   true
        )
    ).

make_pdf(F) :->
    "Compile in a thread, so the window does not freeze"::
    send(F, export),
    get(F, tex_file, Tex),
    send(F, report, progress, 'Compiling %s ...', Tex),
    session_article_doc(Doc),
    config(pdf, zoom, Zoom),
    Inch is 96*Zoom/100,
    px(Inch, Dpi),
    session_number(N),
    thread_create(compile_in_background(F, N, Tex, Doc, Dpi), _, [detached(true)]).

compiled(F, Result:prolog) :->
    (   Result = ok(Pdf)
    ->  problems(Problems),
        length(Problems, N),
        (   N =:= 0
        ->  send(F, report, status, 'PDF created: %s', Pdf)
        ;   send(F, report, warning, 'PDF created, with %d warnings: click one to see its text', N)
        )
    ;   Result = failed(Id, Msg)
    ->  (   session_doc(Doc), doc_node(Doc, Id, _)
        ->  send(F, select, node(Id)),
            title(Doc, Id, T),
            send(F, report, error, 'LaTeX, in node "%s": %s', T, Msg)
        ;   sub_string(Msg, _, _, _, ".cls' not found")
        ->  send(F, report, error,
                 'LaTeX: %s Install the class with the MiKTeX Console', Msg)
        ;   send(F, report, error, 'LaTeX: %s', Msg)
        )
    ;   Result = missing(Prog)
    ->  send(F, report, error, 'Cannot find %s in the PATH', Prog)
    ;   Result = exception(E),
        send(F, report_error, 'PDF not created', E)
    ).


:- pce_end_class(lc_frame).

%   The session number of the project whose code is running

:- dynamic computing/1.

allowed(_, _) :-
    session_trusted,
    !.
allowed(F, Codes) :-
    new(D, lc_consent_dialog(F, Codes)),
    get(D, confirm_centered, F?area?center, Answer),
    send(D, destroy),
    Answer == @on,
    session_trust.

code_folder(Folder) :-
    (   session_file(File)
    ->  file_directory_name(File, Folder)
    ;   working_directory(Folder, Folder)
    ).

run_in_background(F, N, Codes, Folder, Then) :-
    catch(( run_codes(Codes, Folder, Results), Outcome = results(Results) ),
          E, Outcome = exception(E)),
    in_pce_thread(finish_run(F, N, Codes, Outcome, Then)).

finish_run(F, N, Codes, Outcome, Then) :-
    (   object(F)
    ->  send(F, calculated, N, Codes, Outcome, Then)
    ;   retractall(computing(N))
    ).

first_line(Text, Line) :-
    split_string(Text, "\n", " \t\r", Lines),
    member(Line, Lines),
    Line \== "",
    !.
first_line(Text, Text).
