/*  LogicalCompose: the text boxes, the LaTeX editor with its suggestions,
    and the rendered view.
*/
:- module(lc_texts,
          [ finish_render/4
          ]).
:- encoding(utf8).
:- use_module(library(pce)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(ordsets)).
:- use_module(library(broadcast)).
:- use_module(library(filesex)).
:- use_module(lc_canvas).
:- use_module(lc_model).
:- use_module(lc_session).
:- use_module(lc_config).
:- use_module(lc_complete).
:- use_module(lc_links).
:- use_module(lc_popup).
:- use_module(lc_syntax).
:- use_module(lc_render).
:- use_module(lc_problems).
:- use_module(lc_refs).

%   A line of text written in place: the title of an idea or the label of an
%   arrow. Return, or leaving the field, accepts; Escape cancels. The answer
%   goes to the frame after the event, because it destroys the field.

:- pce_begin_class(lc_line_editor, editor, "Write one line in place").

variable(subject, prolog, get, "title(Id, OldTitle) or a(From, To, Style)").
variable(done,    bool := @off, get, "Already accepted or cancelled").

initialise(E, Subject:prolog, Line:string, Columns:int) :->
    send_super(E, initialise, @default, Columns, 1),
    set_text_font(E, _),
    send(E, slot, subject, Subject),
    send(E?scroll_bar, displayed, @off),
    send(E, contents, Line),
    send(E, caret, @default).

line(E, Line:prolog) :<-
    "What was typed, without extra spaces"::
    get(E?contents, value, V),
    text_to_string(V, Text),
    split_string(Text, "\n", " \t\r", Lines),
    atomic_list_concat(Lines, ' ', Line0),
    normalize_space(string(Line), Line0).

typed(E, Id:'event|event_id') :->
    (   popup_key(Id, Action)
    ->  (   Action == close
        ->  send(E, finish, @default)
        ;   Action == choose
        ->  get(E, contents, S),
            send(E, finish, S)
        ;   true
        )
    ;   send_super(E, typed, Id)
    ).

event(E, Ev:event) :->
    "Leaving the field accepts"::
    (   send(Ev, is_a, deactivate_keyboard_focus),
        get(E, contents, S)
    ->  send(E, finish, S)
    ;   true
    ),
    send_super(E, event, Ev).

finish(E, Line:[char_array]) :->
    "@default cancels"::
    (   get(E, done, @on)
    ->  true
    ;   send(E, slot, done, @on),
        get(E, subject, Subject),
        get(E, frame, F),
        (   Line == @default
        ->  Text = cancelled
        ;   send(E, contents, Line),
            get(E, line, Text)
        ),
        in_pce_thread(line_written(F, Subject, Text))
    ).

:- pce_end_class(lc_line_editor).

line_written(F, Subject, Text) :-
    (   object(F), Subject = title(_, _)
    ->  send(F, title_written, Text)
    ;   true
    ).

:- pce_begin_class(lc_note_editor, editor, "Write a note on an idea, under its header").

variable(ident, int, get, "Identifier of the idea").
variable(old, prolog, get, "Note when the field opened").
variable(done, bool := @off, get, "Already accepted or cancelled").

initialise(E, Id:int, Old:prolog, Note:string, Columns:int, Rows:int) :->
    send_super(E, initialise, @default, Columns, Rows),
    set_text_font(E, _),
    send(E, slot, ident, Id),
    send(E, slot, old, Old),
    send(E, wrap, word),
    send(E, background, colour('#fffbe0')),
    send(E, contents, Note),
    send(E, caret, @default).

note_text(E, Text:prolog) :<-
    "What was typed, without blank lines at the ends"::
    get(E?contents, value, V),
    text_to_string(V, Raw),
    clean_note(Raw, Text).

typed(E, Id:'event|event_id') :->
    ( popup_key(Id, close)
    -> send(E, finish, @default)
    ; ctrl_return(Id)
    -> get(E, contents, S),
       send(E, finish, S)
    ; send_super(E, typed, Id)
    ).

event(E, Ev:event) :->
    "Leaving the field accepts"::
    ( send(Ev, is_a, deactivate_keyboard_focus),
      get(E, contents, S)
    -> send(E, finish, S)
    ; true
    ),
    send_super(E, event, Ev).

finish(E, Contents:[char_array]) :->
    "@default cancels"::
    ( get(E, done, @on)
    -> true
    ; send(E, slot, done, @on),
      get(E, ident, Id),
      get(E, frame, F),
      ( Contents == @default
      -> Text = cancelled
      ; send(E, contents, Contents),
        get(E, note_text, Text)
      ),
      in_pce_thread(note_written(F, Id, Text))
    ).

:- pce_end_class(lc_note_editor).

note_written(F, Id, Text) :-
    ( object(F) -> send(F, note_written, Id, Text) ; true ).

clean_note(Raw, Text) :-
    split_string(Raw, "\n", "\r", Lines0),
    maplist(trim_end_line, Lines0, Lines1),
    drop_blank_ends(Lines1, Lines2),
    reverse(Lines2, Lines3),
    drop_blank_ends(Lines3, Lines4),
    reverse(Lines4, Lines),
    atomic_list_concat(Lines, '\n', Atom),
    atom_string(Atom, Text).

trim_end_line(S0, S) :-
    string_codes(S0, Cs0),
    reverse(Cs0, Rs0),
    drop_spaces(Rs0, Rs),
    reverse(Rs, Cs),
    string_codes(S, Cs).

drop_spaces([C|Cs], Rest) :-
    memberchk(C, [32, 9]),
    !,
    drop_spaces(Cs, Rest).
drop_spaces(Cs, Cs).

drop_blank_ends([""|Ls], Rest) :-
    !,
    drop_blank_ends(Ls, Rest).
drop_blank_ends(Ls, Ls).

ctrl_return(Ev) :-
    object(Ev),
    get(Ev, buttons, Buttons),
    Buttons /\ 1 =:= 1,
    return_key(Ev).


                /*******************************
                *       EDITABLE FIELDS        *
                *******************************/

:- pce_begin_class(lc_title_item, text_item, "Title: notifies on every key").

typed(I, Id:event_id) :->
    send_super(I, typed, Id),
    send(I?frame, commit).

:- pce_end_class(lc_title_item).

:- pce_begin_class(lc_editor, editor, "Node text: notifies on every key").

variable(quiet, bool := @off, get, "Suggestions closed with Escape").
variable(wrapped, string*, get, "Text that was selected when \"\\\" was typed").
variable(start,   {text,maths} := text, both, "What the text begins as").

%   The colours are fragments of the text: they follow it while it changes,
%   so that usually only the ones near the caret are replaced. The background
%   and the selection are not theirs.

colour_syntax(E) :->
    get(E, text_buffer, TB),
    get(TB?contents, value, V),
    text_to_string(V, Text),
    get(E, start, Start),
    syntax_parts(Text, Start, Parts),
    sort(Parts, New),
    get(TB, find_all_fragments, Chain),
    chain_list(Chain, Fragments),
    findall(Part-F, ( member(F, Fragments), coloured_part(F, Part) ), Pairs),
    pairs_keys(Pairs, Old0),
    sort(Old0, Old),
    ord_subtract(Old, New, Wrong),
    ord_subtract(New, Old, Missing),
    forall(( Wrong \== [], member(Part-F, Pairs), ord_memberchk(Part, Wrong) ),
           free(F)),
    forall(member(part(Style, From, Len), Missing),
           new(_, fragment(TB, From, Len, Style))).

typed(E, Id:'event|event_id') :->
    (   get(E, suggestions, L),
        popup_key(Id, Action)
    ->  send(E, popup_action, L, Action)
    ;   (   ctrl_space(Id)
        ;   popup_key(Id, choose), \+ return_key(Id),   % Tab, list closed
            get(E, before_caret, Before),
            completion_context(Before, Context),
            ( key_context(Context, _) -> true ; link_context(Context) )
        )
    ->  send(E, suggest_now)
    ;   event_key(Id, 0'}), get(E, link_step, Step)
    ->  get(E, caret, C0), C is C0+Step,
        send(E, caret, C),
        send(E?device, edited),
        send(E, suggest)
    ;   backslash(Id), get(E, selected_range, S-N)
    ->  send(E, start_wrapping, S, N)
    ;   get(E?text_buffer, size, Size0),
        send_super(E, typed, Id),
        send(E?device, edited),
        (   get(E?text_buffer, size, Size0)     % the caret moved, no typing
        ->  send(E, close_suggestions)
        ;   send(E, suggest)
        )
    ).

event(E, Ev:event) :->
    "Leaving the editor closes the suggestions. The wheel scrolls the panel, unless
     a part of the text is hidden"::
    (   send(Ev, is_a, deactivate_keyboard_focus)
    ->  send(E, close_suggestions)
    ;   true
    ),
    \+ ( send(Ev, is_a, wheel), get(E?device, fits, @on) ),
    send_super(E, event, Ev).

%   Suggestions at the caret: see lc_complete and lc_popup

suggestions(E, L:lc_popup) :<-
    get(E?window, member, suggestions, L),
    get(L, editor, E).

close_suggestions(E) :->
    (   get(E, window, W), W \== @nil
    ->  send(W, close_suggestions)
    ;   true
    ).

popup_action(E, L:lc_popup, Action:name) :->
    (   Action == choose
    ->  send(L, choose)
    ;   Action == close
    ->  send(E, slot, quiet, @on),
        send(E, close_suggestions),
        send(E, stop_wrapping)
    ;   popup_step(Action, Step),
        send(L, go, Step)
    ).

before_caret(E, Before:prolog) :<-
    "The paragraph up to the caret"::
    get(E, caret, C),
    get(E?text_buffer, scan, C, line, 0, start, Start),
    get(E?text_buffer, contents, Start, C-Start, S),
    get(S, value, V),
    text_to_string(V, Before).

caret_area(E, Area:area) :<-
    "The line with the caret, in the coordinates of the window"::
    get(E, window, W),
    get(E, caret, C),
    get(E?text_image, character_position, C, P),     % on the base line
    get(E?text_image, absolute_position, W, IP),
    get(E?font, height, FH),
    get(E?font, descent, FD),
    get(P, x, PX), get(P, y, PY), get(IP, x, IX), get(IP, y, IY),
    X is IX+PX, Y is IY+PY+FD-FH,
    new(Area, area(X, Y, 1, FH)).

suggest(E) :->
    "Open, update or close the list"::
    send(E, close_suggestions),
    get(E, before_caret, Before),
    (   completion_context(Before, Context)
    ->  (   get(E, quiet, @off),
            (   Context = cite(_), \+ session_bib(_)
            ->  Choices = [choice("No .bib file yet: choose one ...", choose_bib, 0)]
            ;   get(E, references, Context, Refs),
                choices(Context, Refs, Choices)
            ),
            Choices \== []
        ->  send(E, show_suggestions, Choices)
        ;   true
        )
    ;   send(E, slot, quiet, @off),
        send(E, slot, wrapped, @nil)
    ).

references(E, Context:prolog, Refs:prolog) :<-
    "What to choose from; for a link, the labels or the other ideas"::
    (   Context = link_label(_, _)
    ->  link_labels(Refs)
    ;   Context = link_number(Word, _)
    ->  session_doc(Doc),
        get(E?device, ident, Id),
        get(E?frame, arrow_style, Style),
        link_ideas(Doc, Id, Word, Style, Ideas),
        findall(idea(N, Name, Note),
                ( member(idea(N, I, Note), Ideas), idea_name(Doc, I, Name) ), Refs)
    ;   get(E?frame, references, Context, Refs)
    ).

in_link(E) :->
    "The caret is in a link to another idea, still being written"::
    get(E, before_caret, Before),
    completion_context(Before, Context),
    link_context(Context).

after_caret(E, After:prolog) :<-
    "The rest of the paragraph"::
    get(E, caret, C),
    get(E?text_buffer, scan, C, line, 0, end, End),
    get(E?text_buffer, contents, C, End-C, S),
    get(S, value, V),
    text_to_string(V, After).

link_step(E, Step:int) :<-
    "A brace typed in a link where there is one already: go past it"::
    send(E, in_link),
    \+ get(E, selected_range, _),
    get(E, after_caret, After),
    string_concat("}", _, After),
    (   string_concat("}{", _, After),
        get(E, before_caret, Before), completion_context(Before, link_label(_, _))
    ->  Step = 2
    ;   Step = 1
    ).

suggest_now(E) :->
    "Ctrl+Space: open the list, or say why there is none"::
    send(E, slot, quiet, @off),
    send(E, suggest),
    (   get(E, suggestions, _)
    ->  true
    ;   get(E, before_caret, Before),
        completion_context(Before, Context),
        key_context(Context, _),
        get(E, references, Context, Refs)
    ->  functor(Context, Command, 1),
        Any =.. [Command, ""],
        choices(Any, Refs, All),            % nothing matches: show them all
        (   All == [], Command == ref
        ->  send(E?frame, report, warning,
                 'Nothing to refer to yet: add a section, a figure, a table, an equation or a %slabel', '\\')
        ;   All == []
        ->  send(E?frame, report, warning, 'There are no references in the .bib file')
        ;   send(E, show_suggestions, All)
        )
    ;   send(E?frame, report, status,
             'Nothing to suggest here: type %s for the LaTeX commands', '\\')
    ).

show_suggestions(E, Choices:prolog) :->
    get(E, window, W),
    send(E?frame?canvas, close_list),
    ( get(W, target_list, Old) -> send(Old, destroy) ; true ),
    get(E, font, Font),
    column_width(Font, CW),
    box_width(BW),
    Columns is integer(BW*0.9/CW),
    new(L, lc_popup(E, Choices, Columns)),
    send(L, name, suggestions),
    get(E, caret_area, area(CX, CY, _, CH)),
    Below is CY+CH+2,
    Above is CY-2,
    send(W, display, L, point(0, 0)),
    get(L, area, area(_, _, LW, H)),        % its <-width is in characters
    get(W?visible, y, Top), get(W?visible, height, VH),
    (   Below+H > Top+VH, Above-H >= Top
    ->  Y is Above-H
    ;   Y = Below
    ),
    X is max(8, min(CX, 8+BW-LW)),
    send(L, position, point(X, Y)).

insert_choice(E, Choice:prolog) :->
    "Replace what was typed with the chosen text"::
    (   Choice = choice(_, choose_bib, _)
    ->  send(E, close_suggestions),
        in_pce_thread(choose_bib_for(E))    % after this event
    ;   get(E, before_caret, Before),
        completion_context(Before, Context),
        link_context(Context)
    ->  send(E, insert_link, Context, Choice)
    ;   send(E, insert_text, Choice)
    ).

insert_link(E, Context:prolog, Choice:prolog) :->
    "The label, then the list of the ideas; or the number, and out of the braces"::
    Choice = choice(_, Insert0, _),
    send(E, close_suggestions),
    get(E, after_caret, After),
    context_length(Context, N),
    link_rest(Context, After, Rest, Number),
    get(E, caret, C),
    get(E, text_buffer, TB),
    Start is C-N,
    send(TB, delete, Start, N+Rest),
    (   Context = link_label(_, _)          % it ends with {}
    ->  string_concat(Insert1, "}", Insert0),
        atomics_to_string([Insert1, Number, "}"], Insert),
        ( Number == "" -> Back = 1 ; Back = 0 )
    ;   string_concat(Insert0, "}", Insert), Back = 0
    ),
    send(TB, insert, Start, Insert),
    string_length(Insert, Len),
    send(E, caret, Start+Len-Back),
    send(E?window, keyboard_focus, E),
    send(E?device, edited),
    ( Back =:= 0 -> true ; send(E, suggest) ).

insert_text(E, Choice:prolog) :->
    Choice = choice(_, Insert, Back),
    send(E, close_suggestions),
    get(E, before_caret, Before),
    completion_context(Before, Context),
    context_length(Context, N),
    get(E, caret, C),
    get(E, text_buffer, TB),
    Start is C-N,
    (   key_context(Context, _), get(E, key_rest, Rest)
    ->  true
    ;   get(E, wrapped_rest, Rest)
    ->  true
    ;   Rest = 0
    ),
    (   Context = command(_), Rest > 0      % the selected text goes at the caret
    ->  get(TB, contents, C, Rest, Text)
    ;   new(Text, string(''))
    ),
    send(E, slot, wrapped, @nil),
    send(TB, delete, Start, N+Rest),
    send(TB, insert, Start, Insert),
    string_length(Insert, Len),
    Caret0 is Start+Len-Back,
    send(TB, insert, Caret0, Text),
    get(Text, size, TextLen),
    Caret is Caret0+TextLen,
    send(E, caret, Caret),
    (   key_context(Context, _)
    ->  send(E, close_brace)
    ;   true
    ),
    send(E?window, keyboard_focus, E),
    send(E?device, edited),
    (   Context = command(_), TextLen =:= 0, % \cite{} chosen: now the references
        get(E, before_caret, Now),
        completion_context(Now, Next),
        key_context(Next, _)
    ->  send(E, suggest)
    ;   true
    ).

%   With some text selected, "\" goes before it and the command chosen from the
%   list goes around it. Escape leaves everything as it was.

selected_range(E, Range:prolog) :<-
    "Start-Length of the selected text; fails if there is none"::
    \+ get(E, mark_status, inactive),       % <-selection answers anyway
    get(E, selection, point(A, B)),
    S is min(A, B),
    N is abs(A-B),
    N > 0,
    Range = S-N.

start_wrapping(E, S:int, N:int) :->
    get(E, text_buffer, TB),
    get(TB, contents, S, N, Text),
    send(TB, insert, S, '\\'),
    C is S+1,
    send(E, selection, C, C, inactive),     % and the caret there
    send(E, slot, wrapped, Text),
    send(E, slot, quiet, @off),
    send(E?device, edited),
    send(E, suggest).

wrapped_rest(E, N:int) :<-
    "Length of the text to wrap, if it still follows the caret"::
    get(E, wrapped, Text), Text \== @nil,
    get(Text, size, N),
    get(E, caret, C),
    get(E?text_buffer, contents, C, N, Now),
    send(Now, equal, Text).

stop_wrapping(E) :->
    "Delete the command being typed and select the text again"::
    (   get(E, wrapped_rest, N),
        get(E, before_caret, Before),
        completion_context(Before, command(F))
    ->  context_length(command(F), Len),
        get(E, caret, C),
        S is C-Len,
        End is S+N,
        send(E?text_buffer, delete, S, Len),
        send(E, selection, S, End, active),
        send(E, slot, quiet, @off),
        send(E?device, edited)
    ;   true
    ),
    send(E, slot, wrapped, @nil).

enclose(E, Before:char_array, After:char_array) :->
    "Write Before and After around the selected text, or around the caret"::
    get(E, text_buffer, TB),
    (   get(E, selected_range, S-N) -> true ; get(E, caret, S), N = 0 ),
    End is S+N,
    send(TB, insert, End, After),
    send(TB, insert, S, Before),
    get(Before, size, L1),
    get(After, size, L2),
    (   N =:= 0 -> C is S+L1 ; C is End+L1+L2 ),
    send(E, selection, C, C, inactive),
    send(E?device, edited).

insert_key(E, Command:{cite,ref}) :->
    "Write \\cite{} or \\ref{} after the caret or the selected text, and open its list"::
    Any =.. [Command, ""],
    (   get(E, before_caret, Before),
        completion_context(Before, Context),
        functor(Context, Command, 1)        % already inside one
    ->  send(E?window, keyboard_focus, E),
        send(E, suggest_now)
    ;   Command == ref,
        get(E?frame, references, Any, Refs),
        choices(Any, Refs, [])
    ->  send(E?frame, report, warning,
             'Nothing to refer to yet: add a section, a figure, a table, an equation or a %slabel', '\\')
    ;   ( get(E, selected_range, S-N) -> C is S+N ; get(E, caret, C) ),
        format(string(Text), '\\~w{}', [Command]),
        send(E?text_buffer, insert, C, Text),
        string_length(Text, Len),
        Inside is C+Len-1,
        send(E, selection, Inside, Inside, inactive),
        send(E, slot, wrapped, @nil),
        send(E?window, keyboard_focus, E),
        send(E?device, edited),
        send(E, suggest_now)
    ).

key_rest(E, N:int) :<-
    "Characters of the key after the caret; 0 if it is not a complete key"::
    get(E, caret, C),
    get(E, text_buffer, TB),
    get(TB, size, Size),
    Len is min(200, Size-C),
    get(TB, contents, C, Len, S),
    get(S, value, V),
    string_codes(V, Codes),
    (   append(Key, [End|_], Codes),
        memberchk(End, `},`)
    ->  (   member(X, Key), memberchk(X, ` \t\n\\{`)
        ->  N = 0
        ;   length(Key, N)
        )
    ;   N = 0
    ).

close_brace(E) :->
    "After a key: step over the brace, or add it"::
    get(E, caret, C),
    get(E, text_buffer, TB),
    (   get(TB, character, C, Char),
        memberchk(Char, `},`)
    ->  (   Char == 0'} -> C1 is C+1, send(E, caret, C1) ; true )
    ;   send(TB, insert, C, '}'),
        C1 is C+1,
        send(E, caret, C1)
    ).

:- pce_end_class(lc_editor).

coloured_part(F, part(Style, From, Len)) :-
    get(F, style, Style),
    memberchk(Style, [command, brace, formula, comment, link]),
    get(F, start, From),
    get(F, length, Len).



backslash(Ev) :-
    event_key(Ev, 0'\\).

event_key(Ev, Id) :-
    (   object(Ev) -> get(Ev, id, Id0) ; Id0 = Ev ),
    Id0 == Id.


return_key(Ev) :-
    (   object(Ev) -> get(Ev, id, Id) ; Id = Ev ),
    memberchk(Id, [13, 'RET']).

ctrl_space(Ev) :-
    object(Ev),
    !,
    get(Ev, id, Id),
    get(Ev, buttons, Buttons),
    Buttons /\ 1 =:= 1,
    memberchk(Id, [0, 32]).
ctrl_space(0).

choose_bib_for(E) :-
    (   object(E)
    ->  get(E, frame, F),
        send(F, choose_bibliography),
        (   object(E), session_bib(_)
        ->  send(E?window, keyboard_focus, E),
            send(E, suggest_now)
        ;   true
        )
    ;   true
    ).



                /*******************************
                *          TEXT BOXES          *
                *******************************/

:- pce_global(@lc_box_drag, new(lc_box_drag)).
:- pce_global(@lc_header_double_click,
              new(lc_header_click(left, '', double,
                                  message(@receiver?frame, edit_title,
                                          @receiver?ident)))).
:- pce_global(@lc_box_right_click,
              new(click_gesture(right, '', single,
                                message(@receiver?frame, choose_kind, texts,
                                        @receiver?ident)))).

:- pce_begin_class(lc_header_click, click_gesture, "Click in the header of a box").

verify(G, Ev:event) :->
    on_header(Ev),
    send_super(G, verify, Ev).

:- pce_end_class(lc_header_click).

%   The receiver of the event is a box, and the pointer is in its header

on_header(Ev) :-
    get(Ev, receiver, B),
    get(B, member, header, H),
    get(Ev, position, B, P),
    get(P, y, Y),
    get(H, height, HH),
    Y < HH.

:- pce_begin_class(lc_box(ident), device, "What the two kinds of box have in common").

variable(ident, int, get, "Identifier in the document").

initialise(B, Id:int) :->
    send_super(B, initialise),
    send(B, slot, ident, Id).

title(B, Title:string) :->
    get(B, member, title, T),
    send(T, string, Title).

label(B, Label:string) :->
    "The \\label of a figure, a table or an equation, at the right of the header"::
    get(B, member, label, L),
    send(L, string, Label),
    send(B, fit_header).

note(B, Note:string*) :->
    "The sign of a note on the idea, at the right of the header"::
    get(B, member, note_sign, NS),
    ( Note == @nil
    -> send(NS, displayed, @off)
    ; send(NS, displayed, @on),
      send(NS, help_message, tag, Note)
    ),
    send(B, fit_header).

fit_header(B) :->
    get(B, member, header, H),
    get(H, width, W),
    px(8, Gap),
    get(B, member, label, L),
    get(L, width, LW),
    ( LW > 0
    -> LX is W-LW-Gap,
       send(L, x, LX),
       Right0 = LX
    ; Right0 = W
    ),
    get(B, member, note_sign, NS),
    ( get(NS, displayed, @on)
    -> get(NS, width, NW),
       NX is Right0-NW-Gap,
       send(NS, x, NX),
       Right = NX
    ; Right = Right0
    ),
    get(B, member, title, T),
    get(T, x, TX),
    TW is max(Gap, Right-TX-Gap),
    send(T, margin, TW, clip).

new_width(B, W:int) :->
    "The panel is wider or narrower; the label comes after this"::
    get(B, member, header, H),
    send(H, width, W),
    send(B, fit_header),
    (   get(B, member, paper, P)            % LaTeX draws its image again later
    ->  send(P, width, W)
    ;   send(B, slot, rows, 0),
        ignore(send(B, fit))
    ).

edited(_B) :->
    "Pass the text to the session, if it can be edited"::
    true.

show_passages(_B) :->
    true.

tint(B, Colour:colour) :->
    "Background of the text"::
    (   get(B, member, body, E)
    ->  send(E, background, Colour)
    ;   get(B, member, paper, P),           % seen through the image
        send(P, fill, Colour)
    ).

selected(B, Val:bool) :->
    get(B, member, header, H),
    (   Val == @on
    ->  send(H, pen, 3), send(H, colour, '#1f5fa8')
    ;   send(H, pen, 1), send(H, colour, black)
    ).

event(B, Ev:event) :->
    ( on_sign(B, full_sign, Ev),
      ( send(Ev, is_a, ms_left_down) ; send(Ev, is_a, ms_left_up) )
    -> ( send(Ev, is_a, ms_left_down)
       -> get(B, ident, Id),
          send(B?frame, box_clicked, Id),
          send(B?window, toggle_full, Id)
       ; true
       )
    ; on_note_sign(B, Ev)
    -> ( send(Ev, is_a, ms_left_down)
       -> get(B, ident, Id),
          send(B?frame, toggle_note, Id)
       ; send(Ev, is_a, ms_left_up)
       -> true
       ; send(@lc_box_right_click, event, Ev)
       -> true
       ; send_super(B, event, Ev)
       )
    ; send(@lc_header_double_click, event, Ev)
    -> true
    ; send(@lc_box_right_click, event, Ev)
    -> true
    ; send(@lc_box_drag, event, Ev)
    -> true
    ; ( send(Ev, is_a, ms_left_down)
      -> get(B, ident, Id),
         send(B?frame, box_clicked, Id)
      ; true
      ),
      send_super(B, event, Ev)
    ).

:- pce_end_class(lc_box).

on_note_sign(B, Ev) :-
    on_sign(B, note_sign, Ev).

on_sign(B, Name, Ev) :-
    get(B, member, Name, Sign),
    get(Sign, displayed, @on),
    send(Ev, inside, Sign).

%   The sign at the bottom right of a box: one sheet, or two when the box has the
%   whole height of the panel, as on the windows

:- pce_begin_class(lc_full_sign, figure, "Give a box the height of the panel, or take it back").

initialise(S) :->
    send_super(S, initialise),
    send(S, name, full_sign),
    px(16, W), px(4, A), px(6, C), px(8, L), px(6, M),
    send(S, display, new(F, box(W, W))),
    send(F, fill, colour('#e6ebf2')),
    send(F, colour, '#8a94a3'),
    send(S, display, new(Back, box(M, M)), point(C, A)),
    send(Back, name, back),
    send(S, display, new(Front, box(L, L)), point(A, A)),
    send(Front, name, front),
    forall(member(G, [Back, Front]),
           ( send(G, colour, '#1f5fa8'), send(G, fill, colour(white)) )),
    send(S, full, @off).

full(S, Full:bool) :->
    get(S, member, back, Back),
    get(S, member, front, Front),
    px(4, A), px(6, C), px(8, L), px(6, M),
    send(Back, displayed, Full),
    (   Full == @on
    ->  send(Front, set, A, C, M, M),
        send(S, help_message, tag, 'Back to the height of its text (Shift+F7)')
    ;   send(Front, set, A, A, L, L),
        send(S, help_message, tag, 'As high as the panel (Shift+F7)')
    ).

:- pce_end_class(lc_full_sign).


:- pce_begin_class(lc_edit_box, lc_box, "An idea as a text box").

variable(rows,  int := 0, get, "Rows shown").
variable(fits,  bool := @on, get, "All the text is shown").
variable(full,  int := 0, get, "Height to take in the panel; 0: that of the text").

header_height(H) :- px(26, H).

%   All the boxes are as wide as their panel allows, rounded to whole columns

:- dynamic room_for_boxes/1.

box_width(W) :-
    (   room_for_boxes(W0) -> true ; px(635, W0) ),
    px(200, Min),
    W is max(Min, W0).

initialise(B, Id:int, Kind:name, Title:string, Text:string, Rank:int) :->
    send_super(B, initialise, Id),
    header_height(HH),
    send(B, display, new(E, lc_editor(@default, 40, 2)), point(0, HH)),
    set_text_font(E, Font),
    box_columns(Font, Cols, _),
    send(E, name, body),
    send(E, wrap, word),
    config(colours, proposal, Grey),
    send(E, style, passage, style(background := colour(Grey))),
    forall(member(S, [command, brace, formula, comment, link]),
           ( config(syntax, S, Colour),
             send(E, style, S, style(colour := Colour)) )),
    ( Kind == equation -> send(E, start, maths) ; true ),
    send(E, contents, Text),
    send(E, colour_syntax),
    send(E, size, size(Cols, 2)),
    draw_header(B, Font, Kind, Title, Rank),
    send(B, display, new(_, lc_full_sign)),
    ignore(send(B, fit)).

full(B, Full:int) :->
    "Take this height, or with 0 that of the text"::
    send(B, slot, full, Full),
    send(B, slot, rows, 0),
    ignore(send(B, fit)),
    get(B, member, full_sign, S),
    (   Full =:= 0
    ->  send(S, full, @off),
        get(B, member, body, E),
        send(E, scroll_to, 0)               % all the text is in view again
    ;   send(S, full, @on)
    ).

folded(B, Folded:bool) :->
    "Show only the header"::
    get(Folded, negate, Shown),
    forall(member(Name, [body, full_sign]),
           ( get(B, member, Name, G), send(G, displayed, Shown) )).

text(B, Text:prolog) :<-
    get(B, member, body, E),
    get(E?contents, value, V),
    text_to_string(V, Text).

show_passages(B) :->
    "Grey behind what the AI has rewritten"::
    get(B, member, body, E),
    get(E, text_buffer, TB),
    get(TB, find_all_fragments, message(@arg1?style, equal, passage), Old),
    send(Old, for_all, message(@arg1, free)),
    get(B, ident, Id),
    (   session_passages(Id, Passages)
    ->  forall(( member(passage(S, New, _), Passages), string_length(New, L) ),
               new(_, fragment(TB, S, L, passage)))
    ;   true
    ).

fit(B) :->
    "Fit the height to the number of rows, or to the panel; fail if unchanged"::
    get(B, text, Text),
    get(B, member, body, E),
    get(E, font, Font),
    column_width(Font, CW),
    box_width(W),
    Cols is integer(W/CW),                  % the editor is sized in characters
    Free is (Cols-4)*CW,                    % borders and scroll bar
    split_string(Text, "\n", "", Lines),
    maplist(line_rows(Font, Free), Lines, Rs),
    sum_list(Rs, Rows0),
    header_height(HH),
    get(B, full, Full),
    (   Full =:= 0
    ->  Rows is max(2, Rows0+1)             % margins: otherwise the last one is hidden
    ;   get(Font, height, FH),
        Rows is max(2, floor((Full-HH)/FH))
    ),
    ( Rows > Rows0 -> Fits = @on ; Fits = @off ),
    send(B, slot, fits, Fits),
    \+ get(B, rows, Rows),
    send(B, slot, rows, Rows),
    send(E, set, 0, HH, Cols, Rows),
    get(E, area, area(_, _, EW, EH)),
    get(B, member, full_sign, S),
    get(E?scroll_bar, width, BW),
    px(3, Gap),
    get(S, width, SW), get(S, height, SH),
    X is EW-BW-SW-Gap, Y is HH+EH-SH-Gap,
    send(S, position, point(X, Y)).

%   Rows taken by a paragraph wrapped between words, in a width in pixels
line_rows(Font, Width, Line, Rows) :-
    split_string(Line, " ", "", Words),
    get(Font, width, ' ', Blank),
    foldl(word_rows(Font, Width, Blank), Words, 1-0, Rows-_).

stack_box(B, Y0, Y) :-
    send(B, position, point(8, Y0)),
    get(B, height, H0),
    (   send(B, instance_of, lc_edit_box), get(B, full, Full) -> H is max(H0, Full) ; H = H0 ),
    Y is Y0+H+10.

word_rows(Font, Width, Blank, Word, R0-X0, R-X) :-
    ( Word == "" -> L = 0 ; get(Font, width, Word, L) ),
    X1 is X0+L,
    (   X1 =< Width                         % the trailing space may stick out
    ->  R = R0, X is X1+Blank
    ;   More is integer(L) // integer(Width),
        R is R0+1+More, X is L-More*integer(Width)+Blank
    ).

edited(B) :->
    "Pass the text to the session"::
    get(B, ident, Id),
    get(B, text, S),
    get(B, member, body, E),
    send(E, colour_syntax),
    session_doc(Doc),
    (   doc_node(Doc, Id, node(_, K, T, _, _, _))
    ->  session_edit(Id, K, T, S)
    ;   true
    ),
    send(B, show_passages),
    (   send(B, fit)
    ->  send(B?device, stack)
    ;   true
    ),
    (   session_unsettled(Id), \+ send(E, in_link)
    ->  in_pce_thread(settle_typed(B))      % it draws the boxes again
    ;   true
    ).

:- pce_end_class(lc_edit_box).


settle_typed(B) :-
    (   object(B),
        get(B, ident, Id), session_unsettled(Id),
        get(B, member, body, E), \+ send(E, in_link),
        get(B, frame, F), F \== @nil
    ->  send(F, settle_links)
    ;   true
    ).

%   The editors of XPCE begin with a font whose letters have all the same width

set_text_font(E, Font) :-
    config(texts, font, Family),
    get(E?font, points, Points),
    new(Font, font(Family, normal, Points)),
    send(E, font, Font).

%   An editor counts whole pixels for each column

column_width(Font, CW) :-
    get(Font, avg_char_width, CW0),
    CW is truncate(CW0).

box_columns(Font, Cols, Pixels) :-
    column_width(Font, CW),
    box_width(W0),
    Cols is integer(W0/CW),                 % whole columns
    Pixels is integer(Cols*CW).

draw_header(B, Font, Kind, Title, Rank) :-
    box_columns(Font, _, W),
    header_height(HH),
    node_colour(Kind, Colour0),
    (   Kind == text -> Colour = '#e6ebf2' ; Colour = Colour0 ),
    send(B, display, new(H, box(W, HH))),
    send(H, name, header),
    send(H, fill, colour(Colour)),
    px(6, X1), px(34, X2), px(4, Y), px(44, Rest),
    send(B, display, new(R, text(Rank)), point(X1, Y)),
    send(R, font, bold),
    send(R, colour, '#1f5fa8'),
    send(B, display, new(T, text(Title)), point(X2, Y)),
    send(T, name, title),
    send(T, colour, black),
    title_font(Kind, T),
    TW is W-Rest,
    send(T, margin, TW, clip),
    send(B, display, new(NS, text(' note ')), point(X2, Y)),
    send(NS, name, note_sign),
    send(NS, background, '#fff3b0'),
    send(NS, colour, '#5c4500'),
    send(NS, displayed, @off),
    send(B, display, new(L, text('')), point(X2, Y)),
    send(L, name, label),
    send(L, colour, '#555555').


:- pce_begin_class(lc_view_box, lc_box, "An idea as LaTeX renders it").

initialise(B, Id:int, Kind:name, Title:string, Rank:int, Font:font, What:prolog) :->
    "What is image(Image), empty, waiting or failed(Message, Source)"::
    send_super(B, initialise, Id),
    header_height(HH),
    box_columns(Font, _, W),
    (   What = image(Image)
    ->  new(G, bitmap(Image))
    ;   (   What = failed(Msg, Source)
        ->  format(string(S), "~w~n~n~w", [Msg, Source]), Colour = red
        ;   What == waiting
        ->  S = "...", Colour = '#888888'
        ;   S = "", Colour = black
        ),
        new(G, text(S)),
        send(G, colour, Colour),
        TW is W-20,
        send(G, margin, TW, wrap)
    ),
    get(G, height, GH),
    H is max(GH, HH)+8,
    send(B, display, new(P, box(W, H)), point(0, HH)),
    send(P, name, paper),
    send(P, fill, colour(white)),
    px(1, GX), GY is HH+4,
    send(B, display, G, point(GX, GY)),
    draw_header(B, Font, Kind, Title, Rank).

:- pce_end_class(lc_view_box).

:- pce_begin_class(lc_box_drag, lc_drag_gesture, "Drag a box by its header").

verify(G, Ev:event) :->
    send_super(G, verify, Ev),
    on_header(Ev),
    get(Ev?window, full, none),             % its neighbours are out of sight
    send(Ev?receiver, expose).

terminate(G, Ev:event) :->
    send_super(G, terminate, Ev),
    get(Ev, receiver, B),
    send(B?frame, box_dropped, B).

:- pce_end_class(lc_box_drag).


                /*******************************
                *          OBSERVERS           *
                *******************************/


render_context(context(Project, Bib, Article, Variables)) :-
    session_article(Article),
    session_variables(Variables),
    (   session_file(Project) -> true ; Project = none ),
    (   session_bib(Bib) -> true ; Bib = none ).

render_in_background(P, N, Doc, Context, W, Key) :-
    catch(( render_doc(Doc, Context, W, Dir, Files), Result = done(Dir, Files) ),
          E, Result = exception(E)),
    in_pce_thread(finish_render(P, N, Key, Result)).

redraw_panel(P) :-
    (   object(P) -> send(P, redraw) ; true ).

finish_render(P, N, Key, Result) :-
    (   \+ object(P)
    ->  true
    ;   session_number(N)
    ->  send(P, rendered, Key, Result)
    ;   ( Result = done(Dir, _) -> delete_folder(Dir) ; true ),
        send(P, other_project)
    ).

load_image(Id-image(File), Id-image(Image)) :-
    !,
    new(Image, image(File)),
    get(Image, size, _),                    % read it now: the file goes away
    send(Image, lock_object, @on).
load_image(R, R).

%   ->clear goes back to the top: return to Pos, but not past the contents

keep_scroll(P, Pos) :-
    get(P, bounding_box, BB),
    get(P, visible, V),
    get(Pos, x, X0), get(BB, x, BX), get(BB, width, BW), get(V, width, VW),
    get(Pos, y, Y0), get(BB, y, BY), get(BB, height, BH), get(V, height, VH),
    X is max(min(0, BX), min(X0, BX+BW-VW)),
    Y is max(min(0, BY), min(Y0, BY+BH-VH)),
    send(P, scroll_to, point(X, Y)).



:- pce_begin_class(lc_text_panel, picture, "Observer: the boxes, in text order").

variable(mode,   {edit,view} := edit, get, "view: as LaTeX renders them").
variable(shown,  prolog := none, get, "Key of the images, see lc_render").
variable(images, prolog := none, get, "images(List of Id-Result), see lc_render").
variable(busy,   bool := @off,   get, "LaTeX is running").
variable(font,   font,           get, "Font of the editors: gives the width").
variable(rendered_doc, prolog := none, get, "Document given to LaTeX").
variable(project, prolog := none, get, "session_number/1 of the images").
variable(tints,  prolog := none, get, "The colours shown, see tints/1").
variable(stale,  bool := @off,   get, "To be redrawn when the title is written").
variable(settle, timer*,         get, "Runs while the width is changing").
variable(full,   'int|name' := none, get, "Idea whose box has the whole height").

initialise(P) :->
    panel_size(680, 560, Size),
    send_super(P, initialise, size := Size),
    send(P, background, '#cccccc'),
    new(E, editor),
    set_text_font(E, Font),
    send(P, slot, font, Font),
    free(E),
    listen(P, lc(bibliography), send(P, render)),
    listen(P, lc(document(Doc)), send(P, draw, Doc)),
    listen(P, lc(text(Doc, Id)), send(P, retitle, Doc, Id)),
    listen(P, lc(marks), send(P, show_tints)),
    listen(P, lc(problems), send(P, show_tints)).

unlink(P) :->
    unlisten(P),
    (   get(P, settle, T), T \== @nil -> send(T, stop) ; true ),
    retractall(room_for_boxes(_)),
    send_super(P, unlink).

resize(P) :->
    "The boxes follow the width of the panel"::
    send_super(P, resize),
    (   get(P, font, Font), Font \== @nil
    ->  box_columns(Font, _, W0),
        get(P?visible, width, VW),
        Room is VW-16,                      % 8 at each side
        retractall(room_for_boxes(_)),
        assertz(room_for_boxes(Room)),
        box_columns(Font, _, W),
        (   W =:= W0 -> true ; send(P, new_width, W) ),
        send(P, fill)
    ;   true
    ).

new_width(P, W:int) :->
    get(P, boxes, Boxes),
    get(P?visible, y, VY),
    (   member(Top, Boxes), get(Top, y, Y0), get(Top, height, H0), Y0+H0 > VY
    ->  Above is VY-Y0                      % what is on top stays there
    ;   Top = none
    ),
    session_doc(Doc),
    forall(member(B, Boxes),
           ( send(B, new_width, W),
             get(B, ident, Id),
             ( doc_node(Doc, Id, _)
             -> send(P, show_label, Doc, Id),
                send(P, show_note, Doc, Id)
             ; true
             ) )),
    send(P, stack),
    (   Top == none
    ->  true
    ;   get(Top, y, Y1), get(Top, height, H1),
        Y is max(0, Y1+min(Above, H1-1)),
        send(P, scroll_to, point(0, Y))
    ),
    (   get(P, mode, view)                  % LaTeX, once the width is settled
    ->  (   get(P, settle, T0), T0 \== @nil
        ->  T = T0, send(T, stop)
        ;   new(T, timer(0.5, message(P, settled))),
            send(P, slot, settle, T)
        ),
        send(T, start)
    ;   true
    ).

settled(P) :->
    send(P?settle, stop),
    send(P, render).

show_tints(P) :->
    "Colour the boxes that need attention"::
    (   new_tints(P, Tints)
    ->  get(P, boxes, Boxes),
        forall(member(B, Boxes),
               ( get(B, ident, Id),
                 (   \+ memberchk(Id-_, Tints)
                 ->  Name = white
                 ;   memberchk(Id-passage, Tints),
                     \+ ( member(Id-Other, Tints), Other \== passage )
                 ->  (   get(P, mode, view) -> config(colours, proposal, Name)
                     ;   Name = white           % only the passage is grey
                     )
                 ;   memberchk(Id-Why, Tints),
                     config(colours, Why, Name)
                 ),
                 send(B, tint, colour(Name)),
                 send(B, show_passages) ))
    ;   true
    ).

draw(P, Doc:prolog) :->
    "Recreate the boxes from the document"::
    session_number(N),
    (   get(P, project, N)
    ->  true
    ;   send(P, slot, project, N),
        send(P, slot, full, none),
        send(P, slot, shown, none),         % the ideas have the same numbers
        send(P, slot, images, none)
    ),
    get(P?visible, position, Pos),
    send(P, clear),
    doc_order(Doc, Ids),
    forall(nth1(Rank, Ids, Id),
           ( doc_node(Doc, Id, node(Id, K, T, S, _, _)),
             send(P, new_box, Id, K, T, S, Rank),
             send(P, show_label, Doc, Id),
             send(P, show_note, Doc, Id) )),
    send(P, stack),
    send(P, slot, tints, []),               % the new boxes are white
    send(P, show_tints),
    keep_scroll(P, Pos),
    send(P, fill),
    send(P, render).

new_box(P, Id:int, Kind:name, Title:string, Text:string, Rank:int) :->
    (   get(P, mode, edit)
    ->  new(B, lc_edit_box(Id, Kind, Title, Text, Rank))
    ;   get(P, images, Images),
        (   Images = images(List), memberchk(Id-What0, List) -> true ; What0 = waiting ),
        (   What0 = failed(Msg)
        ->  get(Text, value, Source),
            What = failed(Msg, Source)
        ;   What = What0
        ),
        get(P, font, Font),
        new(B, lc_view_box(Id, Kind, Title, Rank, Font, What))
    ),
    send(P, display, B).

mode(P, Mode:{edit,view}) :->
    send(P, slot, mode, Mode),
    session_doc(Doc),
    send(P, draw, Doc).

render(P) :->
    "In view mode, start LaTeX if the images are out of date"::
    (   get(P, mode, view),
        get(P, busy, @off),
        session_doc(Doc),
        render_context(Context),
        get(P, font, Font),
        box_columns(Font, _, W0),
        render_key(Doc, Context, Key0),
        Key = Key0-W0,
        \+ get(P, shown, Key)
    ->  send(P, slot, busy, @on),
        send(P, slot, rendered_doc, Doc),
        send(P?frame, report, progress, 'Rendering ...'),
        W is W0-4,
        session_number(N),
        thread_create(render_in_background(P, N, Doc, Context, W, Key), _, [detached(true)])
    ;   true
    ).

rendered(P, Key:prolog, Result:prolog) :->
    send(P, slot, busy, @off),
    send(P, slot, shown, Key),
    get(P, rendered_doc, Doc),
    (   Result = done(Dir, Files)
    ->  maplist(load_image, Files, Images),
        catch(delete_directory_and_contents(Dir), _, true),
        send(P, slot, images, images(Images)),
        findall(I, member(I-failed(_), Images), Bad),
        findall(problem(error, I, Msg), member(I-failed(Msg), Images), Failed),
        problems_viewed(Doc, Failed),
        length(Bad, N),
        (   N =:= 0
        ->  send(P?frame, report, status, 'Rendered by LaTeX. F7: back to editing')
        ;   send(P?frame, report, warning, '%d ideas not rendered: see the red text', N)
        )
    ;   Result = exception(E),
        send(P?frame, report_error, 'Not rendered', E)
    ),
    (   get(P, mode, view)
    ->  send(P, redraw)                     % starts again if something changed
    ;   true
    ).

other_project(P) :->
    "LaTeX has ended, but for the project that was open before"::
    send(P, slot, busy, @off),
    send(P, render).

redraw(P) :->
    "Not while a title or a note is being written: its field would be lost"::
    ( ( get(P, title_editor, _) ; get(P, note_editor, _) )
    -> send(P, slot, stale, @on)
    ; send(P, slot, stale, @off),
      session_doc(Doc),
      send(P, draw, Doc),
      get(P?frame?canvas, selection, Sel),
      send(P, mark, Sel)
    ).

edit_title(P, Id:int, Title:string) :->
    "Open a field over the title of a box"::
    get(P, box, Id, B),
    get(B, member, title, T),
    get(B, x, BX), get(B, y, Y), get(T, x, TX),
    get(P, font, Font),
    column_width(Font, CW),
    box_width(W),
    Columns is integer((W-TX)/CW)-2,
    get(Title, value, V), text_to_string(V, Old),
    new(E, lc_line_editor(title(Id, Old), Title, Columns)),
    send(E, name, title_editor),
    X is BX+TX,
    send(P, display, E, point(X, Y)),
    send(P?frame, keyboard_focus, P),
    send(P, keyboard_focus, E).

title_editor(P, E:lc_line_editor) :<-
    get(P, member, title_editor, E).

close_title(P) :->
    get(P, title_editor, E),
    send(E, slot, done, @on),
    send(E, destroy),
    (   get(P, stale, @on)
    ->  in_pce_thread(redraw_panel(P))      % a box may be handling a click
    ;   true
    ).

edit_note(P, Id:int, Note:string) :->
    "Open a field for the note under the header of a box"::
    send(P?frame?canvas, close_list),
    send(P, close_fields),
    send(P, show_box, Id, near),
    get(P, box, Id, B),
    get(B, x, BX), get(B, y, BY),
    header_height(HH),
    get(P, font, Font),
    column_width(Font, CW),
    box_width(W),
    px(12, Margin), px(2, Down),
    Columns is max(24, integer((W-2*Margin)/CW)-3),
    Free is max(20, Columns-2)*CW,
    get(Note, value, V),
    text_to_string(V, Old),
    note_rows(Font, Free, Old, Rows),
    new(E, lc_note_editor(Id, Old, Note, Columns, Rows)),
    send(E, name, note_editor),
    X is BX+Margin, Y is BY+HH+Down,
    send(P, display, E, point(X, Y)),
    send(P, normalise, E),
    send(P?frame, keyboard_focus, P),
    send(P, keyboard_focus, E).

note_editor(P, E:lc_note_editor) :<-
    get(P, member, note_editor, E).

close_note(P) :->
    get(P, note_editor, E),
    send(E, slot, done, @on),
    send(E, destroy),
    ( get(P, stale, @on)
    -> in_pce_thread(redraw_panel(P))
    ; true
    ).

open_list(P, Id:int, Choices:prolog) :->
    "Open a list under the header of a box; the choice goes to the frame"::
    send(P?frame?canvas, close_list),
    send(P, close_suggestions),
    ( get(P, target_list, Old) -> send(Old, destroy) ; true ),
    get(P, box, Id, B),
    get(B, member, title, T),
    get(B, x, BX), get(B, y, BY), get(T, x, TX),
    header_height(HH),
    X is BX+TX, Y0 is BY+HH,
    (   object(@event), send(@event, instance_of, event),    % clicked in the text
        send(@event, is_a, ms_right_up),
        get(@event, position, B, At), get(At, y, DY)
    ->  Y is max(Y0, BY+DY)
    ;   Y = Y0
    ),
    new(L, lc_popup(P, Choices, 40, 16)),
    send(L, name, kinds),
    send(P, display, L, point(X, Y)),
    send(P, normalise, L),
    send(P?frame, keyboard_focus, P).

target_list(P, L:lc_popup) :<-
    get(P, member, kinds, L).

insert_choice(P, Choice:prolog) :->
    "Called by the list of the kinds"::
    Choice = choice(_, What, _),
    get(P, target_list, L),
    send(L, destroy),
    send(P?frame, list_choice, What).

boxes(P, Boxes:prolog) :<-
    "Boxes in text order"::
    session_doc(Doc),
    doc_order(Doc, Ids),
    findall(B, ( member(Id, Ids), get(P, box, Id, B) ), Boxes).

box(P, Id:int, B:lc_box) :<-
    get(P?graphicals, find,
        and(message(@arg1, instance_of, lc_box), @arg1?ident == Id), B).

close_suggestions(P) :->
    (   get(P, member, suggestions, L)
    ->  send(L, destroy)
    ;   true
    ).

close_fields(P) :->
    "A click elsewhere: close the lists, accept the title and the note"::
    send(P, close_suggestions),
    ( get(P, target_list, L) -> send(L, destroy) ; true ),
    ( get(P, title_editor, E), get(E, contents, S) -> send(E, finish, S) ; true ),
    ( get(P, note_editor, N), get(N, contents, S1) -> send(N, finish, S1) ; true ).

event(P, Ev:event) :->
    ( send(Ev, is_a, button),
      send(Ev, is_down)
    -> send(P?frame?canvas, close_list),
       ( ( member(Name, [suggestions, kinds, title_editor, note_editor]),
           get(P, member, Name, G),
           send(Ev, inside, G)
         ; clicking_open_note_sign(P, Ev)
         )
       -> true
       ; send(P?frame, settle_links),
         send(P, close_fields)
       )
    ; true
    ),
    (   get(P, target_list, L),
        send(Ev, is_a, keyboard)
    ->  (   popup_key(Ev, Action)
        ->  (   Action == choose
            ->  send(L, choose)
            ;   Action == close
            ->  send(L, destroy)
            ;   popup_step(Action, Step),
                send(L, go, Step)
            )
        ;   true
        )
    ;   send_super(P, event, Ev)
    ).

stack(P) :->
    "One box below the other"::
    get(P, boxes, Boxes),
    foldl(stack_box, Boxes, 8, _),
    send(P, make_room).

%   One box can take the height of the panel: above it there is only the header of
%   the box before, below it that of the next one. To scroll the panel, or to go to
%   another idea, gives it back the height of its text.

toggle_full(P, Id:int) :->
    "While editing: give a box the height of the panel, or take it back"::
    send(P, close_fields),
    (   get(P, full, Id)
    ->  send(P, leave_full)
    ;   send(P, leave_full),
        send(P, slot, full, Id),
        send(P, fill)
    ),
    get(P, box, Id, B),
    get(B, member, body, E),
    send(P?frame, keyboard_focus, P),
    send(P, keyboard_focus, E).

fill(P) :->
    "Lay out the box with the whole height, if there is one"::
    (   get(P, full, Id), Id \== none
    ->  (   get(P, mode, edit),
            get(P, boxes, Boxes),
            append(Before, [B|After], Boxes), get(B, ident, Id)
        ->  header_height(HH),
            (   last(Before, Prev)
            ->  send(Prev, folded, @on), Above is HH+18
            ;   Prev = B, Above = 8
            ),
            ( After == [] -> Below = 8 ; Below is HH+10 ),
            get(P?visible, height, VH),
            Full is max(1, VH-Above-Below),
            send(B, full, Full),
            send(P, stack),
            get(Prev, y, Y), Top is Y-8,
            send(P, scroll_to, point(0, Top))
        ;   send(P, slot, full, none)       % deleted, or seen as LaTeX renders it
        )
    ;   true
    ).

leave_full(P, Except:[int]) :->
    "Every box as high as its text, unless the high one is Except"::
    get(P, full, Id),
    (   ( Id == none ; Id == Except )
    ->  true
    ;   send(P, slot, full, none),
        send(P, close_suggestions),
        get(P, box, Id, B),
        get(B, y, Y0), get(P?visible, y, VY),
        send(B, full, 0),
        get(P, boxes, Boxes),
        forall(member(O, Boxes), send(O, folded, @off)),
        send(P, stack),
        get(B, y, Y1),
        Y is max(0, Y1-(Y0-VY)),            % its header stays where it is
        send(P, scroll_to, point(0, Y)),
        get(B, member, body, E),
        (   get(P, keyboard_focus, E)
        ->  get(E, caret_area, area(_, CY, _, CH)),
            send(P, show_part, CY, CH)
        ;   true
        )
    ).

scroll_vertical(P, Direction:{forwards,backwards,goto}, Unit:{page,file,line},
                Amount:int, Force:[bool]) :->
    "From the wheel or the scroll bar"::
    send(P, leave_full),
    send_super(P, scroll_vertical, Direction, Unit, Amount, Force).

make_room(P) :->
    "Empty space at the end, so that the last box can scroll to the top"::
    (   get(P, member, room, R)
    ->  true
    ;   send(P, display, new(R, box(1, 1))),
        send(R, name, room),
        send(R, pen, 0)
    ),
    get(P, boxes, Boxes),
    (   last(Boxes, B)
    ->  get(B, y, BY), get(P?visible, height, VH),
        Y is max(0, BY-9+VH)                % 8 above the box, 1 for itself
    ;   Y = 0
    ),
    send(R, position, point(0, Y)).

show_part(P, Y:int, H:int) :->
    "Scroll until the line at Y is well inside the window"::
    get(P?visible, x, X), get(P?visible, y, VY), get(P?visible, height, VH),
    (   ( \+ get(P, full, none) ; Y-H >= VY, Y+2*H =< VY+VH )
    ->  true
    ;   NewY is max(0, Y-VH//3),
        send(P, close_suggestions),
        send(P, scroll_to, point(X, NewY))
    ).

show_box(P, Id:int, Where:{near,top}) :->
    "Scroll to a box: to the top, or only as much as it takes to see it"::
    send(P, leave_full, Id),
    send(P, make_room),                     % the window may have a new size
    get(P, box, Id, B),
    get(B, y, BY), get(B, height, H),
    get(P?visible, x, X), get(P?visible, y, VY), get(P?visible, height, VH),
    Top is BY-8, Bottom is BY+H+8,
    (   ( Where == top ; Top < VY ; Bottom-Top > VH )
    ->  Y = Top
    ;   Y is max(VY, Bottom-VH)
    ),
    (   ( Y =:= VY ; get(P, full, Id) )
    ->  true
    ;   send(P, close_suggestions),
        send(P, scroll_to, point(X, Y))
    ).

retitle(P, Doc:prolog, Id:int) :->
    doc_node(Doc, Id, node(_, _, T, _, _, _)),
    get(P, box, Id, B),
    send(B, title, T),
    send(P, show_label, Doc, Id),
    send(P, show_note, Doc, Id),
    send(P, show_tints),
    send(P, render).

show_label(P, Doc:prolog, Id:int) :->
    get(P, box, Id, B),
    (   node_float(Doc, Id, _, Label) -> true
    ;   node_equation(Doc, Id, Label) -> true
    ;   Label = ""
    ),
    send(B, label, Label).

show_note(P, Doc:prolog, Id:int) :->
    get(P, box, Id, B),
    ( node_note(Doc, Id, Text)
    -> note_lines(Text, Lines),
       send(B, note, Lines)
    ; send(B, note, @nil)
    ).

caret_place(P, Place:prolog) :<-
    "caret(Id, Caret, Text) of the box with the keyboard; none if there is none"::
    (   get(P, keyboard_focus, E), E \== @nil,
        send(E, instance_of, lc_editor)
    ->  get(E, caret, C), get(E?device, ident, Id), get(E?device, text, Text),
        Place = caret(Id, C, Text)
    ;   Place = none
    ).

put_caret(P, Place:prolog) :->
    "In the new boxes, before the same text as in the old ones"::
    (   Place = caret(Id, C0, Text0),
        get(P, box, Id, B), get(B, member, body, E),
        send(E, instance_of, lc_editor)
    ->  get(B, text, Text),
        (   sub_string(Text0, C0, _, 0, After), sub_string(Text, C, _, 0, After) -> true
        ;   string_length(Text, L), C is min(C0, L)
        ),
        send(P, keyboard_focus, E),
        send(E, caret, C)
    ;   true
    ).

flush(P) :->
    "Collect text entered without the keyboard, such as a mouse paste"::
    get(P, boxes, Boxes),
    forall(member(B, Boxes), send(B, edited)).

mark(P, Sel:prolog) :->
    "Highlight without recreating the boxes, so the caret stays"::
    get(P, boxes, Boxes),
    forall(member(B, Boxes),
           (   Sel = node(Id), get(B, ident, Id)
           ->  send(B, selected, @on)
           ;   send(B, selected, @off)
           )).

drop_before(P, B:lc_box, Before:prolog) :<-
    "Id of the box before which B is dropped, or end"::
    get(B, ident, Id),
    get(B, y, Y),
    session_doc(Doc),
    block(Doc, Id, Block),
    get(P, boxes, Boxes),
    (   member(O, Boxes),
        get(O, ident, OId),
        \+ memberchk(OId, Block),
        get(O, y, OY), get(O, height, OH),
        OY+OH//2 > Y
    ->  Before = OId
    ;   Before = end
    ).

:- pce_end_class(lc_text_panel).

note_rows(_, _, "", 5) :- !.
note_rows(Font, Width, Note, Rows) :-
    split_string(Note, "\n", "\r", Lines),
    maplist(line_rows(Font, Width), Lines, Rs),
    sum_list(Rs, Rows0),
    Rows is min(14, max(5, Rows0+1)).

clicking_open_note_sign(P, Ev) :-
    send(Ev, is_a, ms_left_down),
    get(P, note_editor, E),
    get(E, ident, Id),
    get(P, box, Id, B),
    on_note_sign(B, Ev).
