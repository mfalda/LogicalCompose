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
:- use_module(library(pairs)).
:- use_module(library(ordsets)).
:- use_module(library(broadcast)).
:- use_module(library(doc/load)).
:- use_module(lc_model).
:- use_module(lc_session).
:- use_module(lc_latex).
:- use_module(lc_layout).
:- use_module(lc_bib).
:- use_module(lc_complete).
:- use_module(lc_links).
:- use_module(lc_config).
:- use_module(lc_find).
:- use_module(lc_popup).
:- use_module(lc_syntax).
:- use_module(lc_problems).
:- use_module(lc_turtle).
:- use_module(lc_commands).
:- use_module(lc_guide).
:- use_module(lc_insert).
:- use_module(lc_synctex).
:- use_module(lc_package).
:- use_module(lc_recent).
:- use_module(lc_render).
:- use_module(lc_refs).
:- use_module(lc_article).
:- use_module(lc_variables).
:- use_module(lc_ai).
:- use_module(library(filesex)).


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


                /*******************************
                *       NODES AND ARROWS       *
                *******************************/

%   Create objects of these classes with new/2 first, then pass them to
%   send/3. Written directly as an argument, for example
%   send(P, display, lc_node(...)), they are rejected when the swipl-win
%   console is open, and the graph stays empty.

:- pce_global(@lc_link, new(link(link, link, line(0,0,0,0,second)))).
:- pce_global(@lc_move, new(lc_move_gesture)).
:- pce_global(@lc_move_alone, new(lc_move_gesture(s))).   % with Shift
:- pce_global(@lc_connect, new(lc_connect_gesture)).
:- pce_global(@lc_node_double_click,
              new(click_gesture(left, '', double,
                                message(@receiver?frame, go_to_box,
                                        @receiver?ident)))).
:- pce_global(@lc_ref_link, new(link(reference, reference, line(0,0,0,0,second)))).
:- pce_global(@lc_ref_click,
              new(click_gesture(left, '', single,
                                message(@receiver?frame, explain_ref,
                                        @receiver?from?ident,
                                        @receiver?to?ident)))).
:- pce_global(@lc_relation, new(link(relation, relation, line(0,0,0,0,second)))).
:- pce_global(@lc_arrow_click,
              new(click_gesture(left, '', single,
                                message(@receiver?frame, select_edge,
                                        @receiver?from?ident,
                                        @receiver?to?ident,
                                        @receiver?style)))).
:- pce_global(@lc_arrow_double_click,
              new(click_gesture(left, '', double,
                                message(@receiver?frame, edit_arrow,
                                        @receiver?from?ident,
                                        @receiver?to?ident,
                                        @receiver?style)))).

%   The margin of a text breaks lines only at spaces: a long label is broken
%   here, after its hyphens

label_lines(Font, Width, Label, Lines) :-
    (   \+ sub_string(Label, _, _, _, " "),
        split_string(Label, "-", "", [Part|Parts]),
        Parts \== []
    ->  label_lines(Parts, Part, Font, Width, Ls),
        atomic_list_concat(Ls, '\n', Lines)
    ;   Lines = Label
    ).

label_lines([], Line, _, _, [Line]).
label_lines([Part|Parts], Line0, Font, Width, Lines) :-
    string_concat(Line0, "-", Start),
    string_concat(Start, Part, Line),
    get(Font, width, Line, W),
    (   W < Width
    ->  Lines = Lines1, Next = Line
    ;   Lines = [Start|Lines1], Next = Part
    ),
    label_lines(Parts, Next, Font, Width, Lines1).

node_colour(Kind, Colour) :-
    config(colours, Kind, Colour).

title_font(Kind, Title) :-
    (   memberchk(Kind, [abstract, section, subsection])
    ->  send(Title, font, bold)
    ;   true
    ).

%   The sizes below are meant for a font 21 pixels high. On a scaled display
%   (for example at 200%) fonts grow but pixels do not: px/2 converts a size
%   to the display scale and from_px/2 converts it back. Positions in the
%   document stay in the original, unscaled units.
:- dynamic scale_cache/1.

scale(S) :-
    scale_cache(S),
    !.
scale(S) :-
    new(T, text('X')),
    get(T?font, height, H),
    free(T),
    S is max(1.0, H/21),
    asserta(scale_cache(S)).

px(N, P) :-
    scale(S),
    P is round(N*S).

from_px(P, N) :-
    scale(S),
    N is round(P/S).

%   Panel of the given width and height, but no larger than the screen
panel_size(W0, H0, size(W, H)) :-
    get(@display, size, size(DW, DH)),
    px(W0, W1), px(H0, H1),
    W is min(W1, DW*9*W0//(10*1300)),       % 1300: both panels together
    H is min(H1, DH*7//10).

:- pce_begin_class(lc_node(ident), device, "An idea in the graph").

variable(ident, int, get, "Identifier in the document").
variable(kind,  name, get, "Kind of the idea").
variable(faded, bool := @off, get, "Not linked to the selected idea").

handle(w/2, 0,   link, top).
handle(w/2, h,   link, bottom).
handle(0,   h/2, link, left).
handle(w,   h/2, link, right).
%   Dotted arrows start elsewhere: two ideas may have an arrow of each style
handle(w*3/4, 0,     relation, top).
handle(w*3/4, h,     relation, bottom).
handle(0,     h*3/4, relation, left).
handle(w,     h*3/4, relation, right).
handle(w/4,   0,     reference, top).
handle(w/4,   h,     reference, bottom).
handle(0,     h/4,   reference, left).
handle(w,     h/4,   reference, right).

initialise(N, Id:int, Kind:name, Title:string, Rank:int) :->
    send_super(N, initialise),
    send(N, slot, ident, Id),
    send(N, slot, kind, Kind),
    node_colour(Kind, Colour),
    px(170, BW), px(40, BH), px(6, X1), px(28, X2), px(4, Y), px(136, TW),
    send(N, display, new(B, box(BW, BH))),
    send(B, name, frame),
    send(B, radius, 6),
    send(B, fill, colour(Colour)),
    config(nodes, shadow, Size),            % outside the box, whose size stays
    ( Size > 0 -> px(Size, S), S2 is 2*S, send(B, shadow, shadow(S, S, S2)) ; true ),
    px(1, I), px(3, Pen), MW is BW-2*I,     % inside: the outline is for selection
    send(N, display, new(M, box(MW, BH)), point(I, I)),
    send(M, name, border),
    send(M, radius, 5),
    send(M, pen, Pen),
    send(M, displayed, @off),
    send(N, display, new(R, text(Rank)), point(X1, Y)),
    send(R, name, rank),
    send(R, font, bold),
    send(R, colour, '#1f5fa8'),
    send(N, display, new(T, text('')), point(X2, Y)),
    send(T, name, title),
    send(T, colour, black),
    title_font(Kind, T),
    send(T, margin, TW, wrap),
    send(N, title, Title).

title(N, Title:string) :->
    "Update the title and adjust the height"::
    get(N, member, title, T),
    px(136, TW),
    get(Title, value, S),
    label_lines(T?font, TW, S, Lines),
    send(T, string, Lines),
    get(T, height, H0),
    px(40, Min), px(10, Pad),
    H is max(Min, H0+Pad),
    get(N, member, frame, B),
    send(B, height, H),
    px(1, I), MH is H-2*I,
    get(N, member, border, M),
    send(M, height, MH).

proposal(N, Grey:bool) :->
    "Written by the AI, and not accepted yet"::
    get(N, member, frame, B),
    (   get(N, faded, @on)
    ->  Colour = '#fafafa'
    ;   Grey == @on
    ->  config(colours, proposal, Colour)
    ;   get(N, kind, Kind),
        node_colour(Kind, Colour)
    ),
    send(B, fill, colour(Colour)).

variables(N, Values:string*) :->
    "Under the number, a sign to click if the idea uses variables: their values"::
    ( get(N, member, variables, Old) -> send(Old, destroy) ; true ),
    (   Values == @nil
    ->  true
    ;   px(5, X), px(22, Y),
        send(N, display, new(T, text('x=')), point(X, Y)),
        send(T, name, variables),
        send(T, background, '#dbe7f5'),
        send(T, colour, '#1f5fa8'),
        send(T, help_message, tag, Values)
    ).

border(N, Colour:[colour]) :->
    "Coloured border of an idea that needs attention, @default for none"::
    get(N, member, border, M),
    (   Colour == @default
    ->  send(M, displayed, @off)
    ;   send(M, colour, Colour),
        send(M, displayed, @on)
    ).

selected(N, Val:bool) :->
    get(N, member, frame, B),
    (   Val == @on
    ->  send(B, pen, 3), send(B, colour, '#1f5fa8')
    ;   send(B, pen, 1), send(B, colour, black)
    ).

linked(N) :->
    "One arrow away from the selected idea"::
    get(N, member, frame, B),
    config(colours, linked, Colour),
    send(B, pen, 3),
    send(B, colour, Colour).

fade(N) :->
    "Hardly visible: the ideas linked to the selected one stand out"::
    send(N, slot, faded, @on),
    get(N, member, frame, B),
    send(B, colour, '#d0d0d0'),
    send(B, shadow, 0),
    send(N, proposal, @off),
    get(N, member, title, T), send(T, colour, '#b8b8b8'),
    get(N, member, rank, R),  send(R, colour, '#b8b8b8'),
    (   get(N, member, variables, V)
    ->  send(V, colour, '#b8b8b8'), send(V, background, '#fafafa')
    ;   true
    ).

event(N, Ev:event) :->
    (   send(Ev, is_a, ms_left_down),
        get(N, member, variables, V),
        send(Ev, inside, V)
    ->  send(N?frame, edit_variables, N?ident)
    ;   send(@lc_node_double_click, event, Ev)
    ->  true
    ;   send(@lc_move, event, Ev)
    ->  true
    ;   send(@lc_move_alone, event, Ev)
    ->  true
    ;   send(@lc_connect, event, Ev)
    ->  true
    ;   send_super(N, event, Ev)
    ).

:- pce_end_class(lc_node).


:- pce_begin_class(lc_drag_gesture, move_gesture, "Drag; scroll the window past its edge").

initialise(G, Modifier:[modifier]) :->
    send_super(G, initialise, left, Modifier),
    send(G, drag_scroll, search).

event(G, Ev:event) :->
    (   get(G, status, active)
    ->  (   send(Ev, is_a, loc_still)       % would stop the scrolling
        ->  true
        ;   keep_near_window(Ev),
            send_super(G, event, Ev)
        )
    ;   send_super(G, event, Ev)
    ).

scroll(G) :->
    "Called by a timer: one step is 20 pixels, too slow on a scaled display"::
    scroll_steps(N),
    send(G, scroll_steps, N).

scroll_steps(G, N:int) :->
    send_super(G, scroll),
    (   N > 1
    ->  N1 is N-1,
        send(G, scroll_steps, N1)
    ;   true
    ).

:- pce_end_class(lc_drag_gesture).

scroll_steps(N) :-
    config(scrolling, speed, Speed),
    px(Speed, N).

%   XPCE scrolls only while the pointer is less than 50 pixels outside the
%   window, and not past a corner. Moving the event closer removes the limit.
%   On release the event moves inside, so that nothing is dropped out of sight.

keep_near_window(Ev) :-
    get(Ev, window, W),
    get(W, width, WW), get(W, height, WH),
    get(Ev, area_position, W, P),
    get(P, x, X0), get(P, y, Y0),
    (   send(Ev, is_a, ms_left_up) -> Out = 0 ; Out = 40 ),
    clamp(Y0, -Out, WH+Out, Y),
    (   ( Y < 0 ; Y > WH )
    ->  clamp(X0, 0, WW, X)
    ;   clamp(X0, -Out, WW+Out, X)
    ),
    (   X =:= X0, Y =:= Y0
    ->  true
    ;   get(Ev, slot, x, EX), get(Ev, slot, y, EY),
        EX1 is EX+X-X0, EY1 is EY+Y-Y0,
        send(Ev, slot, x, EX1),
        send(Ev, slot, y, EY1)
    ).

clamp(V, Low, High, C) :-
    C is min(max(V, Low), High).


:- pce_begin_class(lc_move_gesture, lc_drag_gesture, "Drag, then check").

terminate(G, Ev:event) :->
    send_super(G, terminate, Ev),
    get(Ev, receiver, N),
    (   get(G?modifier, shift, down) -> Alone = @on ; Alone = @off ),
    send(N?frame, node_dropped, N, Alone).

:- pce_end_class(lc_move_gesture).


:- pce_begin_class(lc_connect_gesture, connect_gesture,
                   "Right button: drag for a new arrow, click for the kinds").

variable(start, prolog, get, "Where the button went down").

initiate(G, Ev:event) :->
    "Draw the line in the style that the arrow will have"::
    get(Ev, position, Ev?window, At),
    get(At, x, X), get(At, y, Y),
    send(G, slot, start, X-Y),
    get(Ev?receiver?frame, arrow_style, Style),
    style_link(Style, Link, Texture),
    send(G, link, Link),
    send_super(G, initiate, Ev),
    send(G?line, texture, Texture).

initialise(G) :->
    send_super(G, initialise, right, '', @lc_link).

terminate(G, Ev:event) :->
    get(Ev, position, Ev?window, At),
    get(At, x, X), get(At, y, Y),
    get(G, start, X0-Y0),
    get(Ev, receiver, N),
    get(N, ident, Id),
    get(N, frame, F),
    ignore(send_super(G, terminate, Ev)),
    px(4, Near),
    (   abs(X-X0) =< Near, abs(Y-Y0) =< Near
    ->  in_pce_thread(send(F, choose_kind, canvas, Id))  % it redraws the graph
    ;   true
    ).

connect(_G, From:graphical, To:graphical, _L:link, _FH:[name], _TH:[name]) :->
    get(From, ident, A),
    get(To, ident, B),
    send(From?frame, connect_nodes, A, B).

:- pce_end_class(lc_connect_gesture).

style_link(solid,  @lc_link,     none).
style_link(dotted, @lc_relation, dotted).


:- pce_begin_class(lc_arrow, connection, "Solid: precedence; dotted: other relation").

variable(style, {solid,dotted}, get, "Style in the document").

initialise(C, From:lc_node, To:lc_node, Style:{solid,dotted}) :->
    style_link(Style, Link, Texture),
    send_super(C, initialise, From, To, Link),
    send(C, slot, style, Style),
    send(C, texture, Texture),
    ( Style == dotted -> send(C, pen, 2) ; true ), % too faint otherwise
    send(C, arrows, second).

show_label(C, Label:string, Why:[string]) :->
    "A text that stays at the middle of the arrow"::
    get(C, device, P),
    new(T, lc_arrow_label(C, Label)),
    ( Why == @default -> true ; send(T, help_message, tag, Why) ),
    send(T, background, C?window?background),
    send(P, display, T),
    new(_, constraint(C, T, identity(center))).

label_text(C, T:lc_arrow_label) :<-
    get(C, hypered, label_text, T).

highlight(C, Colour:name) :->
    send(C, colour, Colour),
    send(C, pen, 3).

linked(C) :->
    show_linked(C).

fade(C) :->
    fade_arrow(C).

event(C, Ev:event) :->
    (   send(@lc_arrow_click, event, Ev)
    ->  true
    ;   send(@lc_arrow_double_click, event, Ev)
    ->  true
    ;   send_super(C, event, Ev)
    ).

:- pce_end_class(lc_arrow).


:- pce_begin_class(lc_ref_arrow, connection, "A reference in the text: see lc_refs").

initialise(C, From:lc_node, To:lc_node) :->
    send_super(C, initialise, From, To, @lc_ref_link),
    send(C, texture, dotted),
    send(C, colour, '#8a8a8a'),
    send(C, arrows, second).

show_label(C) :->
    get(C, device, G),
    new(T, text(ref)),
    new(_, partof_hyper(C, T, label_text, arrow)),
    send(T, name, ref_label),
    send(T, colour, '#8a8a8a'),
    send(T, background, C?window?background),
    send(G, display, T),
    new(_, constraint(C, T, identity(center))).

label_text(C, T:text) :<-
    get(C, hypered, label_text, T).

event(C, Ev:event) :->
    (   send(@lc_ref_click, event, Ev)
    ->  true
    ;   send_super(C, event, Ev)
    ).

linked(C) :->
    show_linked(C).

fade(C) :->
    fade_arrow(C).

:- pce_end_class(lc_ref_arrow).

%   An arrow with the selected idea at one end, or without

show_linked(C) :-
    config(colours, linked, Colour),
    send(C, colour, Colour),
    send(C, pen, 3),
    send(C, expose).

fade_arrow(C) :-
    send(C, colour, '#dcdcdc'),
    ( get(C, label_text, T)
    -> send(T, colour, '#c8c8c8')
    ; true
    ).


:- pce_begin_class(lc_arrow_label, text, "Label of an arrow; a click acts on the arrow").

initialise(T, C:lc_arrow, Label:string) :->
    send_super(T, initialise, Label),
    new(_, partof_hyper(C, T, label_text, arrow)),
    send(T, colour, '#444444').

arrow(T, C:lc_arrow) :<- get(T, hypered, arrow, C).
from(T, N:lc_node) :<- get(T?arrow, from, N).
to(T, N:lc_node) :<- get(T?arrow, to, N).
style(T, S:name) :<- get(T?arrow, style, S).

event(T, Ev:event) :->
    (   send(@lc_arrow_click, event, Ev)
    ->  true
    ;   send(@lc_arrow_double_click, event, Ev)
    ->  true
    ;   send_super(T, event, Ev)
    ).

:- pce_end_class(lc_arrow_label).


%   A line of text written in place: the title of an idea or the label of an
%   arrow. Return, or leaving the field, accepts; Escape cancels. The answer
%   goes to the frame after the event, because it destroys the field.

:- pce_begin_class(lc_line_editor, editor, "Write one line in place").

variable(subject, prolog, get, "title(Id, OldTitle) or a(From, To, Style)").
variable(done,    bool := @off, get, "Already accepted or cancelled").

initialise(E, Subject:prolog, Line:string, Columns:int) :->
    send_super(E, initialise, @default, Columns, 1),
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
    "Leaving the editor closes the suggestions"::
    (   send(Ev, is_a, deactivate_keyboard_focus)
    ->  send(E, close_suggestions)
    ;   true
    ),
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
    get(E?font, avg_char_width, CW),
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


%   Keys that work on the list while it is open. Return does not start a new
%   paragraph then.

popup_key(Ev, Action) :-
    (   object(Ev) -> get(Ev, id, Id) ; Id = Ev ),
    popup_id(Id, Action).

backslash(Ev) :-
    event_key(Ev, 0'\\).

event_key(Ev, Id) :-
    (   object(Ev) -> get(Ev, id, Id0) ; Id0 = Ev ),
    Id0 == Id.

%   The title or, without one, how the text begins

idea_name(Doc, Id, Name) :-
    node_name(Doc, Id, Name0),
    (   normalize_space(string(Name), Name0), Name \== ""
    ->  true
    ;   doc_node(Doc, Id, node(_, _, _, Text, _, _)),
        without_links(Text, Text1),
        normalize_space(string(Line), Text1),
        ( sub_string(Line, 0, 40, _, Start) -> string_concat(Start, " ...", Name) ; Name = Line )
    ).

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

popup_id(cursor_up,   up).
popup_id(cursor_down, down).
popup_id(page_up,     page_up).
popup_id(page_down,   page_down).
popup_id(13,          choose).
popup_id('RET',       choose).
popup_id(9,           choose).
popup_id('TAB',       choose).
popup_id(27,          close).
popup_id('ESC',       close).

popup_step(up,        -1).
popup_step(down,       1).
popup_step(page_up,   -8).
popup_step(page_down,  8).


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
    get(B, member, header, H),
    get(H, width, W),
    get(L, width, LW),
    px(8, Gap),
    X is W-LW-Gap,
    send(L, x, X),
    get(B, member, title, T),
    get(T, x, TX),
    TW is max(Gap, X-TX-Gap),
    send(T, margin, TW, clip).

new_width(B, W:int) :->
    "The panel is wider or narrower; the label comes after this"::
    get(B, member, header, H),
    send(H, width, W),
    get(B, member, title, T),
    px(44, Rest),
    TW is W-Rest,
    send(T, margin, TW, clip),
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
    (   send(@lc_header_double_click, event, Ev)
    ->  true
    ;   send(@lc_box_right_click, event, Ev)
    ->  true
    ;   send(@lc_box_drag, event, Ev)
    ->  true
    ;   (   send(Ev, is_a, ms_left_down)
        ->  get(B, ident, Id),
            send(B?frame, box_clicked, Id)
        ;   true
        ),
        send_super(B, event, Ev)
    ).

:- pce_end_class(lc_box).


:- pce_begin_class(lc_edit_box, lc_box, "An idea as a text box").

variable(rows,  int := 0, get, "Rows shown").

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
    get(E, font, Font),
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
    ignore(send(B, fit)).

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
    "Fit the height to the number of rows; fail if unchanged"::
    get(B, text, Text),
    get(B, member, body, E),
    get(E, font, Font),
    get(Font, avg_char_width, CW),
    box_width(W),
    Cols is integer(W/CW),                  % the editor is sized in characters
    Free is Cols-4,                         % borders and scroll bar
    split_string(Text, "\n", "", Lines),
    maplist(line_rows(Free), Lines, Rs),
    sum_list(Rs, Rows0),
    Rows is max(2, Rows0+1),                % margins: otherwise the last one is hidden
    \+ get(B, rows, Rows),
    send(B, slot, rows, Rows),
    header_height(HH),
    send(E, set, 0, HH, Cols, Rows).

%   Rows taken by a paragraph wrapped between words
line_rows(Cols, Line, Rows) :-
    split_string(Line, " ", "", Words),
    foldl(word_rows(Cols), Words, 1-0, Rows-_).

stack_box(B, Y0, Y) :-
    send(B, position, point(8, Y0)),
    get(B, height, H),
    Y is Y0+H+10.

word_rows(Cols, Word, R0-C0, R-C) :-
    string_length(Word, L),
    C1 is C0+L+1,
    (   C1 =< Cols+1                        % the trailing space may stick out
    ->  R = R0, C = C1
    ;   R is R0+1+L//(Cols+1), C is L mod (Cols+1)+1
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

box_columns(Font, Cols, Pixels) :-
    get(Font, avg_char_width, CW),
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
    send(Ev?receiver, expose).

terminate(G, Ev:event) :->
    send_super(G, terminate, Ev),
    get(Ev, receiver, B),
    send(B?frame, box_dropped, B).

:- pce_end_class(lc_box_drag).


                /*******************************
                *          OBSERVERS           *
                *******************************/

:- pce_begin_class(lc_canvas, picture, "Observer: the graph").

variable(selection, prolog, get, "none, node(Id) or edge(A-B, Style)").
variable(zoom,      num := 1, get, "Only how the graph is shown").
variable(graph,     figure,   get, "Holds the nodes and the arrows").
variable(show_refs, bool := @on, get, "Show the arrows found by lc_refs").
variable(refs,      prolog,   get, "The ones shown, see lc_refs").
variable(tints,     prolog,   get, "The borders shown, see tints/1").
variable(show_links, bool := @off, get, "Highlight what is linked to the selection").

initialise(P) :->
    panel_size(620, 560, Size),
    send_super(P, initialise, size := Size),
    send(P, slot, selection, none),
    send(P, slot, refs, none),
    send(P, slot, tints, []),
    new(G, figure),
    send(P, slot, graph, G),
    send(P, display, G),
    listen(P, lc(document(Doc)), send(P, draw, Doc)),
    listen(P, lc(text(Doc, Id)), send(P, retitle, Doc, Id)),
    listen(P, lc(marks), send(P, show_tints)),
    listen(P, lc(problems), send(P, show_tints)).

unlink(P) :->
    unlisten(P),
    send_super(P, unlink).

event(P, Ev:event) :->
    "The Delete key (Canc) deletes the selected node or arrow"::
    (   send(Ev, is_a, button),
        send(Ev, is_down)
    ->  send(P?frame, settle_links),
        send(P?frame?texts, close_fields),
        (   get(P, target_list, L0),
            \+ send(Ev, inside, L0)
        ->  send(P, target_key, L0, close)
        ;   true
        )
    ;   true
    ),
    (   send(Ev, is_a, keyboard),
        get(Ev, id, 'DEL')
    ->  send(P?frame, delete_selection)
    ;   zoom_event(Ev, Factor)
    ->  get(Ev, area_position, P, At),
        send(P, zoom_by, Factor, At)
    ;   get(P, target_list, L1),
        send(Ev, is_a, keyboard)
    ->  (   popup_key(Ev, Action) -> send(P, target_key, L1, Action) ; true )
    ;   send_super(P, event, Ev)
    ).

'_wants_keyboard_focus'(_P) :->
    "A click in the graph takes the keyboard from the text fields"::
    true.

node_sizes(P, Sizes:prolog) :<-
    "List of Id-size(W,H), in document units"::
    session_doc(Doc),
    doc_order(Doc, Ids),
    maplist(node_size(P), Ids, Sizes).

draw(P, Doc:prolog) :->
    "Redraw everything from the document"::
    Doc = doc(_, As, _),
    get(P?visible, position, Pos),
    send(P, clear),
    new(G, figure),
    send(P, slot, graph, G),
    get(P, zoom, Z),
    set_scale(G, Z),
    send(P, display, G),
    doc_order(Doc, Ids),
    forall(nth1(Rank, Ids, Id),
           ( doc_node(Doc, Id, node(Id, K, _, _, X0, Y0)),
             node_name(Doc, Id, T),
             px(X0, X), px(Y0, Y),
             new(N, lc_node(Id, K, T, Rank)),
             send(G, display, N, point(X, Y)) )),
    forall(member(arrow(A, B, Style, Label), As),
           ( get(P, node, A, NA),
             get(P, node, B, NB),
             send(G, display, new(C, lc_arrow(NA, NB, Style))),
             (   arrow_why(Doc, A-B, Style, Why)
             ->  why_lines(Why, Tag),
                 send(C, help_message, tag, Tag)
             ;   Tag = @default
             ),
             (   Label == "" -> true ; send(C, show_label, Label, Tag) ),
             send(C, hide) )),              % behind the nodes
    send(P, slot, refs, none),
    send(P, draw_refs, Doc),
    forall(member(Id, Ids), send(P, show_variables, Doc, Id)),
    send(P, slot, tints, []),               % the new nodes have no border
    send(P, show_tints),
    keep_in_sight(P, Pos),
    send(P, mark_selection).

retitle(P, Doc:prolog, Id:int) :->
    node_name(Doc, Id, T),
    get(P, node, Id, N),
    send(N, title, T),
    send(P, show_variables, Doc, Id),
    send(P, show_tints),
    get(P, refs, Refs),
    send(P, draw_refs, Doc),
    (   get(P, show_links, @on), \+ get(P, refs, Refs)
    ->  send(P, draw, Doc)                  % other ideas are linked now
    ;   true
    ).

show_tints(P) :->
    "Border of the nodes that need attention"::
    (   new_tints(P, Tints)
    ->  get(P?graph?graphicals, find_all, message(@arg1, instance_of, lc_node), Ns),
        chain_list(Ns, Nodes),
        forall(member(N, Nodes),
               ( get(N, ident, Id),
                 (   memberchk(Id-proposal, Tints) -> Grey = @on ; Grey = @off ),
                 send(N, proposal, Grey),
                 (   member(Id-Why, Tints), \+ memberchk(Why, [proposal, passage])
                 ->  atom_concat(Why, ' border', Entry),
                     config(colours, Entry, Name),
                     send(N, border, colour(Name))
                 ;   send(N, border, @default)
                 ) ))
    ;   true
    ).

show_variables(P, Doc:prolog, Id:int) :->
    "A sign on the node, if the idea uses some"::
    get(P, node, Id, N),
    idea_variables(Doc, Id, Used),
    (   Used == []
    ->  send(N, variables, @nil)
    ;   maplist(variable_line, Used, Lines),
        atomic_list_concat(Lines, '\n', Values),
        send(N, variables, Values)
    ).

draw_refs(P, Doc:prolog) :->
    "The arrows found by lc_refs, if they changed"::
    (   get(P, show_refs, @on) -> doc_refs(Doc, Refs, _) ; Refs = [] ),
    (   get(P, refs, Refs0), Refs0 == refs(Refs)
    ->  true
    ;   send(P, slot, refs, refs(Refs)),
        get(P, graph, G),
        send(G?graphicals, for_all,
             if(message(@arg1, instance_of, lc_ref_arrow),
                message(@arg1, destroy))),
        doc_edges(Doc, Solid),
        forall(( member(ref(A, B, _), Refs),    % a solid arrow is enough
                 \+ memberchk(A-B, Solid),
                 \+ memberchk(B-A, Solid) ),
               ( get(P, node, A, NA),
                 get(P, node, B, NB),
                 send(G, display, new(C, lc_ref_arrow(NA, NB))),
                 send(C, show_label),
                 send(C, hide) ))
    ).

%   Used for the kinds, and to ask which figure or table an arrow refers to if
%   the idea has more than one

open_list(P, Id:int, Choices:prolog) :->
    "Open a list under the idea; the choice goes to the frame"::
    send(P?frame?texts, close_fields),
    send(P, close_list),
    new(L, lc_popup(P, Choices, 40, 16)),
    send(L, name, targets),
    get(P, node, Id, N),
    get(N, area, area(X0, Y0, _, H)),
    Y1 is Y0+H,
    get(P, window_point, point(X0, Y1), At),
    send(P, display, L, At),
    send(P, normalise, L),
    send(P?frame, keyboard_focus, P).

close_list(P) :->
    ( get(P, target_list, Old) -> send(Old, destroy) ; true ).

target_list(P, L:lc_popup) :<-
    get(P, member, targets, L).

target_key(P, L:lc_popup, Action:name) :->
    (   Action == choose
    ->  send(L, choose)
    ;   Action == close
    ->  send(L, destroy),
        send(P?frame, report, status, 'Nothing changed')
    ;   popup_step(Action, Step),
        send(L, go, Step)
    ).

insert_choice(P, Choice:prolog) :->
    "Called by the list"::
    Choice = choice(_, What, _),
    get(P, target_list, L),
    send(L, destroy),
    send(P?frame, list_choice, What).

toggle_refs(P) :->
    get(P?show_refs, negate, Show),
    send(P, slot, show_refs, Show),
    session_doc(Doc),
    (   get(P, show_links, @on) -> send(P, draw, Doc) ; send(P, draw_refs, Doc) ).

node(P, Id:int, N:lc_node) :<-
    get(P?graph?graphicals, find,
        and(message(@arg1, instance_of, lc_node), @arg1?ident == Id), N).

arrow(P, A:int, B:int, Style:name, C:lc_arrow) :<-
    get(P?graph?graphicals, find,
        and(message(@arg1, instance_of, lc_arrow),
            @arg1?from?ident == A, @arg1?to?ident == B,
            @arg1?style == Style), C).

%   Pan and zoom. library(pan_zoom) is not used because it keeps the pan in the
%   figure: the scroll bars, and the scrolling while a node is dragged, would
%   not know about it. Here the pan is the scroll position, and the figure is
%   only scaled. The two methods below are the only conversions; the gestures
%   get their coordinates from XPCE, which knows the scale of the figure.

graph_point(P, At:point, Q:point) :<-
    "From the coordinates of the window to those of the nodes"::
    get(P, zoom, Z),
    get(At, x, X0), get(At, y, Y0),
    X is round(X0/Z), Y is round(Y0/Z),
    new(Q, point(X, Y)).

window_point(P, At:point, Q:point) :<-
    get(P, zoom, Z),
    get(At, x, X0), get(At, y, Y0),
    X is round(X0*Z), Y is round(Y0*Z),
    new(Q, point(X, Y)).

zoom_by(P, Factor:num, At:point) :->
    "Zoom; the point At, relative to the visible part, does not move"::
    get(P, zoom, Z0),
    clamp(Z0*Factor, 0.25, 3, Z),
    (   Z =:= Z0
    ->  true
    ;   get(P?visible, x, VX), get(P?visible, y, VY),
        get(At, x, AX), get(At, y, AY),
        X is round((VX+AX)*Z/Z0-AX),
        Y is round((VY+AY)*Z/Z0-AY),
        send(P, show_at, Z, point(X, Y))
    ).

show_at(P, Z:num, Pos:point) :->
    send(P, slot, zoom, Z),
    get(P, graph, G),
    set_scale(G, Z),
    keep_in_sight(P, Pos),
    Percent is round(Z*100),
    send(P?frame, report, status, 'Zoom %d%%', Percent).

actual_size(P) :->
    "100%, around the centre of what is visible"::
    get(P, zoom, Z),
    F is 1/Z,
    send(P, zoom_centre, F).

zoom_centre(P, Factor:num) :->
    "Zoom around the centre of what is visible"::
    get(P?visible, width, W), get(P?visible, height, H),
    X is W//2, Y is H//2,
    send(P, zoom_by, Factor, point(X, Y)).

fit(P) :->
    "Show the whole graph, no larger than 100%"::
    get(P, zoom, Z0),
    send(P, compute),
    get(P?graph, area, area(X0, Y0, W0, H0)),
    get(P?visible, width, VW), get(P?visible, height, VH),
    (   W0 =:= 0
    ->  true
    ;   px(12, M),
        W is W0/Z0, H is H0/Z0,             % size at 100%
        Fit is min((VW-2*M)/W, (VH-2*M)/H),
        clamp(Fit, 0.25, 1, Z),
        X is round(X0/Z0*Z-(VW-W*Z)/2),
        Y is round(Y0/Z0*Z-(VH-H*Z)/2),
        send(P, show_at, Z, point(X, Y))
    ).

select(P, Sel:prolog) :->
    send(P, slot, selection, Sel),
    ( Sel = node(_) -> true ; send(P, slot, show_links, @off) ),
    session_doc(Doc),
    send(P, draw, Doc).

reveal(P, Id:int) :->
    "Scroll until a node is well inside the window, if it is not all there"::
    get(P, node, Id, N),
    get(N, area, area(X, Y, W, H)),
    X2 is X+W, Y2 is Y+H,
    get(P, window_point, point(X, Y), point(Left, Top)),
    get(P, window_point, point(X2, Y2), point(Right, Bottom)),
    get(P, visible, area(VX, VY, VW, VH)),
    reveal(Left, Right, VX, VW, NX),
    reveal(Top, Bottom, VY, VH, NY),
    ( NX-NY == VX-VY -> true ; send(P, scroll_to, point(NX, NY)) ).

centre(P, Ids:prolog) :->
    "Scroll until some nodes, such as the two ends of an arrow, are in the middle"::
    new(R, area(0, 0, 0, 0)),
    forall(member(Id, Ids),
           ( get(P, node, Id, N), send(R, union, N?area) )),
    get(P, window_point, R?center, point(X, Y)),
    get(P?visible, width, W), get(P?visible, height, H),
    Left is X-W//2, Top is Y-H//2,
    keep_in_sight(P, point(Left, Top)).

mark_selection(P) :->
    get(P, selection, Sel),
    (   Sel = node(Id), get(P, node, Id, N)
    ->  ( get(P, show_links, @on) -> send(P, mark_links, Id) ; true ),
        send(N, selected, @on)
    ;   Sel = edge(A-B, Style), get(P, arrow, A, B, Style, C)
    ->  send(C, highlight, '#1f5fa8')
    ;   true
    ).

show_links(P, Show:bool) :->
    send(P, slot, show_links, Show),
    session_doc(Doc),
    send(P, draw, Doc).

%   Arrows of all kinds, in both directions. They have just been drawn: what is
%   linked comes to the front, the rest fades.

mark_links(P, Id:int) :->
    links(P, Id, Linked, Others, Before, After),
    append(Before, After, Ids),
    get(P?graph?graphicals, find_all, message(@arg1, instance_of, lc_node), Ns),
    chain_list(Ns, Nodes),
    forall(member(C, Others), send(C, fade)),
    forall(member(C, Linked), send(C, linked)),
    forall(( member(N, Nodes), get(N, ident, I), I \== Id ),
           (   memberchk(I, Ids)
           ->  send(N, linked), send(N, expose)
           ;   send(N, fade)
           )),
    get(P, node, Id, Node),
    send(Node, expose),
    forall(( member(C, Linked), get(C, label_text, T) ), send(T, expose)).

warn_path(P, Ids:prolog) :->
    "Mark the arrows along a path in red"::
    session_doc(Doc),
    send(P, draw, Doc),
    forall(append(_, [A,B|_], Ids),
           ( get(P, arrow, A, B, solid, C), send(C, highlight, red) )).

:- pce_end_class(lc_canvas).

%   The arrows of an idea and the other ones; Before and After are the ideas at
%   the other ends of those that come to it and of those that leave it

links(P, Id, Linked, Others, Before, After) :-
    get(P?graph?graphicals, find_all,
        or(message(@arg1, instance_of, lc_arrow),
           message(@arg1, instance_of, lc_ref_arrow)), Cs),
    chain_list(Cs, Arrows),
    findall(e(A, B, C), ( member(C, Arrows), get(C?from, ident, A), get(C?to, ident, B) ), Es),
    findall(C, ( member(e(A, B, C), Es), ( A == Id -> true ; B == Id ) ), Linked),
    findall(C, ( member(e(A, B, C), Es), A \== Id, B \== Id ), Others),
    findall(A, member(e(A, Id, _), Es), Before0), sort(Before0, Before),
    findall(B, member(e(Id, B, _), Es), After0),  sort(After0, After).

%   New position of a window of the given size, so that From-To is near its
%   middle; the present one if From-To is already inside

reveal(From, To, Position, Size, New) :-
    (   From >= Position, To =< Position+Size
    ->  New = Position
    ;   New is max(min(0, From-8), (From+To-Size)//2)
    ).

%!  tints(-Tints)
%   The ideas that need attention, for the graph and the text boxes: Id-Why,
%   where Why is error, warning, transition or proposal, as in the .ini. If an
%   idea is there more than once, the first one wins; in the graph, a proposal
%   is grey and may also have the border of the others. The passages that the AI
%   has rewritten are not shown in the graph.

tints(Tints) :-
    session_marks(Marks),
    session_proposals(Proposals),
    problems(Problems),
    findall(Id-Why,
            (   member(problem(Why, Id, _), Problems)
            ;   member(Id, Marks), Why = transition
            ;   member(Id, Proposals), Why = proposal
            ;   session_passages(Id, _), Why = passage
            ),
            Tints).

%   Fails if panel P shows them already
new_tints(P, Tints) :-
    tints(Tints),
    \+ get(P, tints, Tints),
    send(P, slot, tints, Tints).

%   Ctrl and the wheel, or two fingers on a trackpad. A notch is 15 degrees.
zoom_event(Ev, Factor) :-
    send(Ev, is_a, wheel),
    !,
    get(Ev, buttons, Buttons),
    Buttons /\ 1 =:= 1,
    get(Ev, rotation, Angle),
    Factor is 1.15**(-Angle/15).
zoom_event(Ev, Factor) :-
    send(Ev, is_a, pinch_update),
    get(Ev, scale, Factor).

set_scale(Figure, Z) :-
    new(T, transform),
    send(T, set, Z, 0, 0, Z, 0, 0),
    send(Figure, transform, T).

%   Scroll the graph, also past its edges, but never out of sight

keep_in_sight(P, Pos) :-
    get(Pos, x, X0), get(Pos, y, Y0),
    send(P, compute),
    get(P?graph, area, area(GX, GY, GW, GH)),
    get(P?visible, width, VW), get(P?visible, height, VH),
    px(60, M),                              % this much stays visible
    MX is min(M, GW), MY is min(M, GH),
    clamp(X0, GX+MX-VW, GX+GW-MX, X),
    clamp(Y0, GY+MY-VH, GY+GH-MY, Y),
    send(P, scroll_to, point(X, Y)).

:- pce_begin_class(lc_pan_gesture, gesture, "Left button on the empty graph: pan").

variable(from, prolog, get, "Pointer and scroll position at the start").

initialise(G) :->
    send_super(G, initialise, left),
    send(G, cursor, move).

initiate(G, Ev:event) :->
    get(Ev, receiver, P),
    get(Ev, area_position, P, At),
    get(At, x, X), get(At, y, Y),
    get(P?visible, x, VX), get(P?visible, y, VY),
    SX is X+VX, SY is Y+VY,
    send(G, slot, from, SX-SY).

drag(G, Ev:event) :->
    get(Ev, receiver, P),
    get(Ev, area_position, P, At),
    get(At, x, X), get(At, y, Y),
    get(G, from, SX-SY),
    X1 is SX-X, Y1 is SY-Y,
    new(Pos, point(X1, Y1)),
    keep_in_sight(P, Pos).

:- pce_end_class(lc_pan_gesture).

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

node_size(P, Id, Id-size(W, H)) :-
    get(P, node, Id, N),
    get(N, width, PW), get(N, height, PH),
    from_px(PW, W), from_px(PH, H).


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

initialise(P) :->
    panel_size(680, 560, Size),
    send_super(P, initialise, size := Size),
    send(P, background, '#cccccc'),
    new(E, editor),
    get(E, font, Font),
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
        (   W =:= W0 -> true ; send(P, new_width, W) )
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
             (   doc_node(Doc, Id, _) -> send(P, show_label, Doc, Id) ; true ) )),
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
        send(P, slot, shown, none),         % the ideas have the same numbers
        send(P, slot, images, none)
    ),
    get(P?visible, position, Pos),
    send(P, clear),
    doc_order(Doc, Ids),
    forall(nth1(Rank, Ids, Id),
           ( doc_node(Doc, Id, node(Id, K, T, S, _, _)),
             send(P, new_box, Id, K, T, S, Rank),
             send(P, show_label, Doc, Id) )),
    send(P, stack),
    send(P, slot, tints, []),               % the new boxes are white
    send(P, show_tints),
    keep_scroll(P, Pos),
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
    "Not while a title is being written: its field would be lost"::
    (   get(P, title_editor, _)
    ->  send(P, slot, stale, @on)
    ;   send(P, slot, stale, @off),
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
    get(P?font, avg_char_width, CW),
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
    "A click elsewhere: close the lists, accept the title"::
    send(P, close_suggestions),
    (   get(P, target_list, L) -> send(L, destroy) ; true ),
    (   get(P, title_editor, E), get(E, contents, S) -> send(E, finish, S) ; true ).

event(P, Ev:event) :->
    ( send(Ev, is_a, button),
        send(Ev, is_down)
    -> send(P?frame?canvas, close_list),
        ( \+ ( member(Name, [suggestions, kinds, title_editor]),
               get(P, member, Name, G),
               send(Ev, inside, G) )
        -> send(P?frame, settle_links),
           send(P, close_fields)
        ; true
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
    (   Y-H >= VY, Y+2*H =< VY+VH
    ->  true
    ;   NewY is max(0, Y-VH//3),
        send(P, close_suggestions),
        send(P, scroll_to, point(X, NewY))
    ).

show_box(P, Id:int, Where:{near,top}) :->
    "Scroll to a box: to the top, or only as much as it takes to see it"::
    send(P, make_room),                     % the window may have a new size
    get(P, box, Id, B),
    get(B, y, BY), get(B, height, H),
    get(P?visible, x, X), get(P?visible, y, VY), get(P?visible, height, VH),
    Top is BY-8, Bottom is BY+H+8,
    (   ( Where == top ; Top < VY ; Bottom-Top > VH )
    ->  Y = Top
    ;   Y is max(VY, Bottom-VH)
    ),
    (   Y =:= VY
    ->  true
    ;   send(P, close_suggestions),
        send(P, scroll_to, point(X, Y))
    ).

retitle(P, Doc:prolog, Id:int) :->
    doc_node(Doc, Id, node(_, _, T, _, _, _)),
    get(P, box, Id, B),
    send(B, title, T),
    send(P, show_label, Doc, Id),
    send(P, show_tints),
    send(P, render).

show_label(P, Doc:prolog, Id:int) :->
    get(P, box, Id, B),
    (   node_float(Doc, Id, _, Label) -> true
    ;   node_equation(Doc, Id, Label) -> true
    ;   Label = ""
    ),
    send(B, label, Label).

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


:- pce_begin_class(lc_preview, view, "Observer: the generated LaTeX").

initialise(V) :->
    send_super(V, initialise, size := size(80, 30)),
    send(V, editable, @off),
    listen(V, lc(document(_)), send(V, show_doc)),
    listen(V, lc(text(_, _)), send(V, show_doc)),
    listen(V, lc(marks), send(V, show_doc)),
    send(V, show_doc).

unlink(V) :->
    unlisten(V),
    send_super(V, unlink).

show_doc(V) :->
    session_article_doc(Doc),
    doc_body(Doc, Body),
    send(V, contents, Body),
    send(V, editable, @off).

:- pce_end_class(lc_preview).


                /*******************************
                *      TITLE AND AUTHORS       *
                *******************************/

:- pce_begin_class(lc_problem_list, browser, "All the errors and warnings").

variable(shown_height, int*, get, "Height to go back to, if hidden").
variable(mode,         {problems,arrows} := problems, get, "What the list shows").
variable(arrows,       prolog, get, "The arrows, as listed").

initialise(B) :->
    config(problems, lines, Lines),
    send_super(B, initialise, 'Problems', size(100, Lines)),
    send(B, name, problems),
    forall(member(Why, [error, warning]),
           ( config(colours, Why, Name),
             send(B, style, Why, style(background := colour(Name))) )),
    config(colours, proposal, Grey),
    send(B, style, proposal, style(background := colour(Grey))),
    send(B, select_message, message(B, go, @arg1)),
    send(B, open_message, message(B, open_item, @arg1)),
    listen(B, lc(problems), send(B, fill)),
    listen(B, lc(document(_)), send(B, fill)),      % other titles or numbers
    send(B, fill).

unlink(B) :->
    unlisten(B),
    send(B, clear),                         % see lc_popup
    send_super(B, unlink).

mode(B, Mode:{problems,arrows}) :->
    send(B, slot, mode, Mode),
    send(B, fill).

fill(B) :->
    (   get(B, mode, arrows)
    ->  send(B, fill_arrows)
    ;   send(B, fill_problems)
    ).

fill_arrows(B) :->
    "The doubtful ones first, then those to be checked, those without a reason, the others"::
    (   get(B, selection, DI), DI \== @nil,
        get(B, arrows, Old), get(DI, key, K), nth1(K, Old, Selected)
    ->  true
    ;   Selected = none
    ),
    session_doc(Doc),
    reasons(Doc, Rows),
    findall(E, member(row(_, E, _), Rows), Es),
    send(B, slot, arrows, Es),
    send(B, clear),
    (   Rows == []
    ->  send(B, append, dict_item(0, 'No arrows'))
    ;   forall(nth1(I, Rows, row(By, _, Line)),
               ( row_style(By, Style),
                 send(B, append, dict_item(I, Line, @nil, Style)) ))
    ),
    (   nth1(N, Es, Selected)
    ->  get(B, member, N, Item),
        send(B, selection, Item),
        send(B, normalise, Item)
    ;   true
    ).

fill_problems(B) :->
    problems(Problems),
    session_doc(Doc),
    doc_order(Doc, Ids),
    send(B, clear),
    (   Problems == []
    ->  send(B, append,
             dict_item(0, 'No problems. After "Create PDF" (F5), those found by LaTeX are listed here as well'))
    ;   forall(nth1(I, Problems, problem(Why, Id, Msg)),
               ( problem_text(Doc, Ids, Why, Id, Msg, Label),
                 send(B, append, new(DI, dict_item(I, Label, @nil, Why))),
                 send(DI, attribute, ident, Id) ))
    ).

go(B, Item:dict_item) :->
    "Click: go to the idea or the arrow, in the middle of the graph"::
    (   get(B, mode, arrows)
    ->  (   get(B, arrows, Es), get(Item, key, I), nth1(I, Es, e(A, S, Style))
        ->  send(B?frame, select_edge, A, S, Style),
            send(B?frame?canvas, centre, [A,S])
        ;   true
        )
    ;   get(Item, attribute, ident, Id)
    ->  (   Id =:= 0
        ->  send(B?frame, report, status,
                 'This is not in an idea, but in the preamble, the title or the references')
        ;   send(B?frame, go_to_box, Id),
            send(B?frame?canvas, centre, [Id])
        )
    ;   true
    ).

open_item(B, Item:dict_item) :->
    "Double-click on an arrow: its label and reason"::
    (   get(B, mode, arrows),
        get(B, arrows, Es), get(Item, key, I), nth1(I, Es, e(A, S, Style))
    ->  send(B?frame, edit_arrow, A, S, Style)
    ;   true
    ).

:- pce_end_class(lc_problem_list).

row_style(doubt,  warning).
row_style(ai,     proposal).
row_style(none,   @default).
row_style(author, @default).

%   row(By, e(From, To, Style), Line) for each arrow, in text order in each group

reasons(Doc, Rows) :-
    Doc = doc(_, As, _),
    doc_order(Doc, Ids),
    findall(k(R, NA, NB)-row(By, e(A, B, Style), Line),
            ( member(arrow(A, B, Style, Label), As),
              ( arrow_why(Doc, A-B, Style, why(Text, By)) -> true ; Text = "", By = none ),
              nth1(R, [doubt, ai, none, author], By),
              nth1(NA, Ids, A), nth1(NB, Ids, B),
              title(Doc, A, TA), title(Doc, B, TB),
              state_name(By, State),
              ( Label == "" -> L = "to" ; L = Label ),
              format(string(Line), "~w   ~w ~w  [~w]  ~w ~w:  ~w", [State, NA, TA, L, NB, TB, Text]) ),
            Pairs0),
    keysort(Pairs0, Pairs),
    pairs_values(Pairs, Rows).

state_name(doubt,  'Doubtful').
state_name(ai,     'To check').
state_name(none,   'No reason').
state_name(author, 'Reason').

problem_text(Doc, Ids, Why, Id, Msg, Label) :-
    ( Why == error -> Name = 'Error' ; Name = 'Warning' ),
    (   nth1(N, Ids, Id)
    ->  title(Doc, Id, T),
        format(string(Label), "~w   ~w ~w:  ~w", [Name, N, T, Msg])
    ;   format(string(Label), "~w   ~w", [Name, Msg])
    ).


:- pce_begin_class(lc_article_dialog, dialog, "Title, authors and template").

no_template('As in the preamble file').

initialise(D, F:frame) :->
    send_super(D, initialise, 'Title and authors'),
    new(_, partof_hyper(F, D, article_dialog, main_window)),
    send(D, transient_for, F),
    session_article(article(Title, Authors, Template, Keywords)),
    keywords_text(Keywords, KeywordsText),
    send(D, append, new(TI, text_item(title, Title))),
    send(TI, label, 'Title:'),
    send(TI, length, 70),
    send(D, append, new(M, menu(template, cycle))),
    send(M, label, 'Template:'),
    no_template(None),
    send(M, append, None),
    templates(Pairs),
    forall(member(Name-_, Pairs), send(M, append, Name)),
    (   Template \== "", \+ memberchk(Template-_, Pairs)
    ->  send(M, append, Template)           % no longer in the .ini
    ;   true
    ),
    (   Template == "" -> send(M, selection, None) ; send(M, selection, Template) ),
    send(D, append, new(KI, text_item(keywords, KeywordsText))),
    send(KI, label, 'Keywords:'),
    send(KI, length, 70),
    send(D, append, label(hint, 'Authors, one for each line:  Name; affiliation; e-mail')),
    send(D, append, new(E, editor(@default, 70, 5))),
    send(E, name, authors),
    authors_text(Authors, Text),
    send(E, contents, Text),
    send(D, append, button(ok, message(D, accept))),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, resize_message, @nil).

accept(D) :->
    get(D, member, title, TI),
    get(TI, selection, V1), plain_text(V1, T0),
    normalize_space(string(Title), T0),
    get(D, member, template, M),
    get(M, selection, V3), plain_text(V3, Sel),
    (   no_template(None), atom_string(None, Sel) -> Template = "" ; Template = Sel ),
    get(D, member, authors, E),
    get(E, contents, V2), plain_text(V2, Text),
    text_authors(Text, Authors),
    get(D, member, keywords, KI),
    get(KI, selection, V4), plain_text(V4, KeywordsText),
    text_keywords(KeywordsText, Keywords),
    send(D, destroy),
    session_set_article(article(Title, Authors, Template, Keywords)).

:- pce_end_class(lc_article_dialog).


%   The variables, see lc_variables, that are in the title or text of an idea, and
%   those that they are made of

idea_variables(Doc, Id, Used) :-
    session_variables(Variables),
    (   Variables \== [], doc_node(Doc, Id, node(_, _, Title, Text, _, _))
    ->  atomic_list_concat([Title, '\n', Text], Both0),
        atom_string(Both0, Both),
        variables_behind(Variables, Both, Used)
    ;   Used = []
    ).

variable_line(variable(Name, N, Def), Line) :-
    findall(A, ( between(1, N, I), format(string(A), "{#~d}", [I]) ), As),
    atomics_to_string(As, Args),
    split_string(Def, "\n", " \t\r", Ls),
    atomic_list_concat(Ls, ' ', D),
    format(string(Line), "\\~w~w = ~w", [Name, Args, D]).

:- pce_begin_class(lc_variables_dialog, dialog, "The author's variables").

variable(editing, prolog := none, get, "Name of the one in the fields").
variable(idea,    int*,           get, "Its variables stand out").

initialise(D, F:frame) :->
    send_super(D, initialise, 'Variables'),
    new(_, partof_hyper(F, D, variables, main_window)),
    send(D, transient_for, F),
    send(D, append, label(hint, 'Write \\name{} in the texts: the list after \\ suggests it.')),
    send(D, append, new(B, list_browser(@default, 80, 9))),
    send(B, name, variables),
    send(B, select_message, message(D, edit, @arg1?key)),
    send(B, style, used, style(font := bold)),
    send(D, append, new(NI, text_item(name, ''))),
    send(NI, label, 'Name:  \\'),
    send(NI, length, 25),
    send(D, append, new(M, menu(arguments, cycle))),
    send(M, label, 'Arguments:'),
    forall(between(0, 9, I), send(M, append, I)),
    send(D, append, new(DI, text_item(definition, ''))),
    send(DI, label, 'Stands for:'),
    send(DI, length, 60),
    send(D, append, new(R, label(reporter)), next_row),
    send(R, length, 60),
    send(D, append, button(save, message(D, save))),
    send(D, append, button(new, message(D, empty))),
    send(D, append, button(delete, message(D, remove))),
    send(D, append, button(close, message(D, destroy))),
    send(D, default_button, save),
    send(D, resize_message, @nil),
    listen(D, lc(document(_)), send(D, fill)),
    listen(D, lc(text(_, _)), send(D, fill)),
    send(D, empty).

unlink(D) :->
    unlisten(D),
    send_super(D, unlink).

show_idea(D, Id:[int]) :->
    "Those of the idea in bold, and the first one in the fields"::
    ( Id == @default -> send(D, slot, idea, @nil) ; send(D, slot, idea, Id) ),
    send(D, fill),
    (   Id \== @default,
        session_doc(Doc),
        idea_variables(Doc, Id, [variable(Name, _, _)|_])
    ->  title(Doc, Id, T),
        send(D, edit, Name),
        send(D, report, status, 'In bold: those in "%s"', T)
    ;   true
    ).

fill(D) :->
    "The list, also after an Undo"::
    get(D, member, variables, B),
    session_variables(Vs),
    session_doc(Doc),
    (   get(D, idea, Id), Id \== @nil -> idea_variables(Doc, Id, Used) ; Used = [] ),
    send(B, clear),
    forall(member(V, Vs),
           ( V = variable(Name, _, _),
             variable_line(V, Line),
             session_variable_uses(Name, Uses),
             include(integer, Uses, Ideas),
             length(Ideas, N),
             ( N =:= 0 -> Where = "not used" ; N =:= 1 -> Where = "in 1 idea"
             ; format(string(Where), "in ~d ideas", [N]) ),
             format(string(Label), "~w     (~w)", [Line, Where]),
             ( memberchk(V, Used) -> Style = used ; Style = @default ),
             send(B, append, dict_item(Name, Label, @nil, Style)) )),
    get(D, editing, Now),
    (   Now \== none, memberchk(variable(Now, _, _), Vs)
    ->  atom_string(Key, Now),
        get(B, member, Key, Item),
        send(B, selection, Item),
        send(B, normalise, Item)
    ;   send(D, slot, editing, none)
    ).

edit(D, Name0:name) :->
    "Put a variable in the fields"::
    atom_string(Name0, Name),
    session_variables(Vs),
    memberchk(variable(Name, N, Def), Vs),
    send(D, slot, editing, Name),
    send(?(D, member, name), selection, Name),
    send(?(D, member, arguments), selection, N),
    send(?(D, member, definition), selection, Def),
    get(D, member, variables, B),
    send(B, selection, Name0),
    send(D, report, status, '').

empty(D) :->
    "Empty fields, for a new one"::
    send(D, slot, editing, none),
    send(?(D, member, name), selection, ''),
    send(?(D, member, arguments), selection, 0),
    send(?(D, member, definition), selection, ''),
    send(D, fill),
    send(?(D, member, variables), selection, @nil),
    send(D, report, status, ''),
    send(D, keyboard_focus, ?(D, member, name)).

save(D) :->
    "Add the variable in the fields, or change the selected one"::
    send(D, commit_texts),
    get(D, editing, Old),
    get(?(D, member, name), selection, V1), plain_text(V1, Name0),
    split_string(Name0, "", " \t\\", [Name]),
    get(?(D, member, arguments), selection, N),
    get(?(D, member, definition), selection, V2), plain_text(V2, Def0),
    split_string(Def0, "", " \t", [Def]),
    Variable = variable(Name, N, Def),
    session_variables(Vs),
    preamble_text(Preamble),
    (   memberchk(Variable, Vs), Old == Name
    ->  send(D, report, status, 'Nothing has changed')
    ;   variable_problem(Variable, Old, Vs, Preamble, Message)
    ->  send(D, report, warning, '%s', Message)
    ;   session_end_edit,
        ( memberchk(variable(Old, N0, _), Vs) -> true ; N0 = N ),
        session_set_variable(Old, Variable, Result),
        (   Result == ok
        ->  send(D, slot, editing, Name),
            send(D, fill),
            session_variable_uses(Name, Uses),
            (   N0 \== N, Uses \== []
            ->  send(D, report, warning,
                     'Saved, but \\%s is already in use: check its arguments there', Name)
            ;   Old \== none, Old \== Name
            ->  send(D, report, status, 'Now \\%s, also in the texts', Name)
            ;   send(D, report, status, 'Saved')
            )
        ;   send(D, refused, Old, Result)
        )
    ).

remove(D) :->
    "Delete the selected one; its value takes its place in the texts"::
    send(D, commit_texts),
    get(D, editing, Old),
    (   Old == none
    ->  send(D, report, status, 'Select a variable first')
    ;   session_end_edit,
        session_variable_uses(Old, Uses),
        session_set_variable(Old, none, Result),
        (   Result == ok
        ->  send(D, empty),
            (   Uses == []
            ->  send(D, report, status, 'Deleted \\%s', Old)
            ;   send(D, report, status, 'Deleted \\%s: its value is now in the texts. Undo brings it back', Old)
            )
        ;   send(D, refused, Old, Result)
        )
    ).

commit_texts(D) :->
    "What is being written in the main window is not lost"::
    ( get(D, main_window, F) -> send(F, commit) ; true ).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

refused(D, Name:name, Why:prolog) :->
    (   Why == article
    ->  send(D, report, warning,
             '\\%s is in File > Title and authors, which Undo does not cover: change it there first', Name)
    ;   Why == arguments
    ->  send(D, report, warning,
             '\\%s has arguments and is still in use: take it out of the texts first', Name)
    ;   Why = proposal(Id),
        session_doc(Doc),
        title(Doc, Id, T),
        send(D, report, warning,
             '\\%s is in a passage in grey of "%s": accept it or put the original back first', Name, T)
    ).

:- pce_end_class(lc_variables_dialog).

%   The preamble that the .tex will have

preamble_text(Preamble) :-
    (   session_file(File), project_preamble(File, Pre), exists_file(Pre)
    ->  read_file_to_string(Pre, Preamble, [encoding(utf8)])
    ;   default_preamble(Preamble)
    ).

                /*******************************
                *         PAGES OF THE PDF     *
                *******************************/

%   The image of a page is loaded when the page is drawn, and only the last
%   ones stay in memory: a page takes some 15 Mb on a 4K screen.

:- pce_begin_class(lc_pdf_page, box, "A page of the PDF").

variable(file,  name,   get,  "PNG file").
variable(page,  int,    get,  "Number of the page").
variable(image, image*, both, "The contents, if loaded").

initialise(P, File:name, N:int, W:int, H:int) :->
    send_super(P, initialise, W, H),
    send(P, slot, file, File),
    send(P, slot, page, N).

'_redraw_area'(P, A:area) :->
    send_super(P, '_redraw_area', A),
    (   get(P, image, @nil)
    ->  send(P, image, image(P?file)),
        send(P?window, loaded, P)
    ;   true
    ),
    get(P?area, position, point(X, Y)),
    send(P, draw_image, P?image, X, Y).

:- pce_end_class(lc_pdf_page).

:- pce_begin_class(lc_pdf_view, picture, "The last PDF").

variable(files,      name,           get, "Folder of the last PDF").
variable(resolution, int,            get, "Pixels for each inch").
variable(loaded,     chain := new(chain), get, "Pages with an image").

initialise(V, Files:name, Dpi:int, Pages:prolog) :->
    Pages = [page(_, W, H)|_],
    px(40, Margins), % and the scroll bar
    VW is W+Margins, VH is H+Margins,
    get(@display, size, size(_, DH)),
    Height is min(VH, DH*3//4),
    send_super(V, initialise, 'PDF', size(VW, Height)),
    send(V, name, pdf),
    send(V, background, grey85),
    send(V, recogniser,
         click_gesture(left, '', double,
                       message(V, clicked, ?(@event, position, V)))),
    send(V, show, Files, Dpi, Pages).

show(V, Files:name, Dpi:int, Pages:prolog) :->
    "Show another PDF, at the same height"::
    get(V, visible, area(_, Y, _, _)),
    send(V, slot, files, Files),
    send(V, slot, resolution, Dpi),
    send(V?loaded, clear),
    send(V, clear),
    px(8, Gap),
    foldl(add_page(V, Gap), Pages, 1-Gap, _),
    send(V, scroll_to, point(0, Y)).

loaded(V, P:lc_pdf_page) :->
    get(V, loaded, Ps),
    send(Ps, append, P),
    (   get(Ps, size, N), N > 6
    ->  get(Ps, delete_head, Old),
        send(Old, image, @nil)
    ;   true
    ).

clicked(V, Pos:point) :->
    "Double-click: go to the text of that place"::
    ( get(V, find, Pos, message(@arg1, instance_of, lc_pdf_page), P),
        get(V?frame, hypered, main_window, F)
    -> get(V, resolution, Dpi),
        object(Pos, point(MX, MY)),
        get(P?area, position, point(PX, PY)),
        X is (MX-PX)*72/Dpi, Y is (MY-PY)*72/Dpi,
        send(F, pdf_clicked, P?page, X, Y)
    ; true
    ).

show_place(V, Place:prolog) :->
    "A frame around a place given in points"::
    Place = place(N, X0, Y0, W0, H0),
    get(V, find, @default,
        and(message(@arg1, instance_of, lc_pdf_page), @arg1?page == N), P),
    get(V, resolution, Dpi),
    get(P?area, position, point(PX, PY)),
    px(3, D),
    X is PX + round(X0*Dpi/72)-D,  Y is PY + round(Y0*Dpi/72)-D,
    W is round(W0*Dpi/72)+2*D,     H is round(H0*Dpi/72)+2*D,
    ignore(( get(V, member, place, Old), send(Old, free) )),
    send(V, display, new(B, box(W, H)), point(X, Y)),
    send(B, name, place),
    config(colours, 'transition border', Colour),
    send(B, colour, colour(Colour)),
    px(2, Pen),
    send(B, pen, Pen),
    get(V, visible, area(_, VY, _, VH)),
    (   Y > VY, Y+H < VY+VH
    ->  true
    ;   Top is max(0, Y-VH//4),
        send(V, scroll_to, point(0, Top))
    ).

:- pce_end_class(lc_pdf_view).

add_page(V, Gap, page(File, W, H), N-Y, N1-Y1) :-
    send(V, display, lc_pdf_page(File, N, W, H), point(Gap, Y)),
    N1 is N+1,
    Y1 is Y+H+Gap.

%   The files of the last PDF, and the document it was made from. The folder
%   is temporary.

:- dynamic last_pdf/4.                      % Files, Dpi, Pages, Doc

new_last_pdf(Files, Dpi, Pages, Doc) :-
    forget_last_pdf,
    assertz(last_pdf(Files, Dpi, Pages, Doc)).

forget_last_pdf :-
    forall(retract(last_pdf(Files, _, _, _)), delete_folder(Files)).

delete_folder(Dir) :-
    catch(delete_directory_and_contents(Dir), _, true).

:- at_halt(forget_last_pdf).


:- pce_begin_class(lc_model_dialog, dialog, "The models of Ollama").

variable(next, prolog, get, "What to do then: ask(Id, Command) or none").

initialise(D, F:frame, Models:prolog, Next:prolog) :->
    send_super(D, initialise, 'Model for the AI'),
    new(_, partof_hyper(F, D, model_dialog, main_window)),
    send(D, transient_for, F),
    send(D, slot, next, Next),
    length(Models, N),
    Rows is max(4, min(15, N)),
    send(D, append, new(B, list_browser(@default, 60, Rows))),
    send(B, name, models),
    forall(member(model(Name, Where), Models),
           ( (   Where == cloud
             ->  atom_concat(Name, '   (cloud: your text would leave this computer)', Text)
             ;   Text = Name
             ),
             send(B, append, dict_item(Name, Text)) )),
    config(ai, model, Current),
    (   get(B, member, Current, Item)
    ->  send(B, selection, Item), send(B, normalise, Item)
    ;   true
    ),
    send(B, open_message, message(D, accept)),
    send(D, append, label(hint, 'The choice is written in logicalcompose.ini.')),
    send(D, append, button(ok, message(D, accept))),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, default_button, ok).

accept(D) :->
    get(D, member, models, B),
    ( get(B, selection, Item), Item \== @nil
    -> get(Item, key, Model),
        get(D, next, Next),
        get(D, main_window, F),
        send(D, destroy),
        send(F, model_chosen, Model, Next)
    ; send(D, report, warning, 'Choose a model')
    ).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

:- pce_end_class(lc_model_dialog).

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
                Choice = choice(Name, ai(Id, Command), 0)
            ),
            Choices).

can_rewrite(Kind, Text) :-
    memberchk(Kind, [text, abstract, section, subsection]),
    \+ normalize_space(string(""), Text).

no_abstracts('this project has no .bib file: File > Bibliography...') :-
    \+ ( session_bib(Bib), exists_file(Bib) ),
    !.
no_abstracts('no entry of the .bib file has an abstract') :-
    session_bib(Bib),
    bib_abstracts(Bib, Pairs),
    \+ ( member(_-Abstract, Pairs), Abstract \== "" ).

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

%   The reason of an arrow, for the small window that opens over it

why_lines(why(Text, By), Lines) :-
    ( By == author -> S = Text ; string_concat("AI, to be checked: ", Text, S) ),
    split_string(S, " \n", " ", Words),
    lines(Words, 60, Ls),
    atomic_list_concat(Ls, '\n', Lines).

lines([W|Ws], Width, Lines) :-
    line(Ws, W, Width, Lines).

line([], L, _, [L]).
line([W|Ws], L0, Width, Lines) :-
    format(string(L1), "~w ~w", [L0, W]),
    (   string_length(L1, N), N =< Width
    ->  line(Ws, L1, Width, Lines)
    ;   Lines = [L0|Ls],
        line(Ws, W, Width, Ls)
    ).

finish_question(F, N, Id, Command, Result) :-
    (   retract(ai_job(N)), object(F)
    ->  send(F, answered, Id, Command, Result)
    ;   true                                % stopped, or the window is closed
    ).


%   An abstract goes above all the ideas, the conclusions below them

article_places(doc(Ns, _, _), Items0, Items) :-
    findall(Y, member(node(_, _, _, _, _, Y), Ns), Ys),
    (   Items0 = [item(abstract, T, S)]
    ->  min_list([90|Ys], Min),
        Y1 is Min-70,
        Items = [item(abstract, T, S, 30-Y1)]
    ;   Items0 = [item(K1, T1, S1), item(K2, T2, S2)],
        max_list([0|Ys], Max),
        Y1 is Max+90, Y2 is Max+160,
        Items = [item(K1, T1, S1, 30-Y1), item(K2, T2, S2, 265-Y2)]
    ).

:- pce_begin_class(lc_arrow_dialog, dialog, "Label and reason of an arrow").

variable(arrow, prolog, get, "a(From, To, Style)").

initialise(D, F:frame, Arrow:prolog) :->
    send_super(D, initialise, 'Arrow'),
    new(_, partof_hyper(F, D, arrow_dialog, main_window)),
    send(D, transient_for, F),
    send(D, slot, arrow, Arrow),
    Arrow = a(A, B, Style),
    session_doc(Doc),
    Doc = doc(_, As, _),
    memberchk(arrow(A, B, Style, Label), As),
    ( arrow_why(Doc, A-B, Style, why(Text, By)) -> true ; Text = "", By = none ),
    title(Doc, A, TA), title(Doc, B, TB),
    format(string(Names), "From \"~w\" to \"~w\"", [TA, TB]),
    send(D, append, label(names, Names)),
    send(D, append, new(TI, text_item(label, Label))),
    send(TI, label, 'Label:'),
    send(TI, length, 40),
    arrow_labels(Pairs),
    findall(L, member(L-_, Pairs), Labels),
    Chain =.. [chain|Labels],
    send(TI, value_set, Chain),
    written_by(By, Hint),
    send(D, append, label(hint, Hint)),
    send(D, append, new(E, editor(@default, 70, 6))),
    send(E, name, why),
    send(E, wrap, word),
    send(E, contents, Text),
    send(D, append, button(ok, message(D, accept, @off))),
    (   By == ai
    ->  send(D, append, button(accept_reason, message(D, accept, @on)))
    ;   true
    ),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, resize_message, @nil).

written_by(none,   'Reason, not printed in the article:').
written_by(author, 'Reason, not printed in the article:').
written_by(ai,     'Reason written by the AI, to be checked:').
written_by(doubt,  'The AI has a doubt: write your reason, or empty this text if the arrow is right as it is:').

accept(D, Mine:bool) :->
    "A reason of the AI stays to be checked, unless it is accepted or changed"::
    get(D, arrow, Arrow),
    Arrow = a(A, B, Style),
    get(D, member, label, TI),
    get(TI, selection, V1), plain_text(V1, L0),
    normalize_space(string(Label), L0),
    get(D, member, why, E),
    get(E, contents, V2), plain_text(V2, T0),
    normalize_space(string(Text), T0),
    session_doc(Doc),
    (   arrow_why(Doc, A-B, Style, why(Old, _)) -> true ; Old = "" ),
    (   Mine == @off, Text == Old
    ->  Why = same
    ;   Why = why(Text, author)
    ),
    get(D, main_window, F),
    send(D, destroy),
    send(F, arrow_written, Arrow, Label, Why).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

:- pce_end_class(lc_arrow_dialog).

:- pce_begin_class(lc_ai_bar, dialog, "What the AI is doing, above the status line").

variable(target,  prolog := none, get, "Where the answer is, see answer_place/2").
variable(message, string*,        get, "What it says now; @nil if hidden").

initialise(D) :->
    send_super(D, initialise),
    send(D, name, ai_bar),
    send(D, gap, size(6, 3)),
    send(D, append, button(show, message(D?frame, show_answer))),
    send(D, append, button(stop, message(D?frame, stop_ai)), right),
    send(D, append, button(close, message(D, close)), right),
    send(D, append, label(text, ''), right).

tell(D, State:{working,ready,failed}, Text:char_array, Target:[prolog]) :->
    "Say it until the next question, or until it is closed"::
    send(D, slot, message, Text),
    (   Target == @default -> true ; send(D, slot, target, Target) ),
    forall(member(Name-When, [show-ready, stop-working]),
           ( get(D, member, Name, B),
             ( State == When -> send(B, active, @on) ; send(B, active, @off) ) )),
    get(D, member, close, C),
    ( State == working -> send(C, active, @off) ; send(C, active, @on) ),
    get(D, member, text, L),
    ( State == failed -> send(L, colour, '#b00000') ; send(L, colour, black) ),
    send(L, selection, Text),
    send(D, height_now, D?bounding_box?bottom_side+4).

close(D) :->
    send(D, slot, message, @nil),
    send(D, slot, target, none),
    send(D, height_now, 0).

height_now(D, H:int) :->
    get(D, tile, T),
    (   get(T, ideal_height, H)
    ->  true
    ;   send(T, ideal_height, H),
        get(T, root, Root),
        send(Root, compute),
        send(Root, layout)
    ).

:- pce_end_class(lc_ai_bar).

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


:- pce_begin_class(lc_table_dialog, dialog, "Rows and columns, or cells, of a table").

initialise(D, F:frame) :->
    send_super(D, initialise, 'Table'),
    new(_, partof_hyper(F, D, table_dialog, main_window)),
    send(D, transient_for, F),
    send(D, append, new(R, int_item(rows, 3, @default, 1, 100))),
    send(R, label, 'Rows, with the heading:'),
    send(D, append, new(C, int_item(columns, 3, @default, 1, 26))),
    send(C, label, 'Columns:'),
    send(D, append, label(hint, 'Or write or paste the cells here: a line for each row, \
with | or Tab between the cells.')),
    send(D, append, label(hint2, 'The cells of a spreadsheet can be pasted as they are. \
The first row is the heading.')),
    send(D, append, new(E, editor(@default, 70, 8))),
    send(E, name, cells),
    send(D, append, button(ok, message(D, accept))),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, resize_message, @nil).

accept(D) :->
    get(D, member, cells, E),
    get(E, contents, V), plain_text(V, Cells),
    get(D, member, rows, RI),    get(RI, selection, Rows),
    get(D, member, columns, CI), get(CI, selection, Columns),
    integer(Rows), integer(Columns),
    table_text(Cells, Rows, Columns, Text),
    get(D, main_window, F),
    send(D, destroy),
    send(F, insert_table, Text).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

:- pce_end_class(lc_table_dialog).

plain_text(V0, Text) :-
    (   object(V0) -> get(V0, value, V) ; V = V0 ),
    text_to_string(V, Text).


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
    ->  get(Texts, box, Id, B),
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

list_choice(F, What:prolog) :->
    "From a list opened with open_list"::
    (   What = connect(A, B, Target)
    ->  send(F, connect_with_ref, A, B, Target)
    ;   What = kind(Id, Kind)
    ->  send(F, change_kind, Id, Kind)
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
    session_marks(Marks),
    findall(choice("Transition read again", reread(Id), 0),
            memberchk(Id, Marks), Marked),
    ai_choices(Id, AI),
    append([Kinds, Marked, AI], Choices),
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
        (   ai_article_question(Command, Article, Title, Question)
        ->  send(F, send_question, 0, Command-none, Model, Question, What)
        ;   send(F, report, warning, 'AI: the article has no text yet')
        )
    ;   Command == rewrite, session_passages(Id, _)
    ->  send(F, report, warning,
             'AI: this idea already has a new text in grey. Accept it, or put the original back')
    ;   Command == evidence, no_abstracts(Why)
    ->  send(F, report, warning, 'AI: %s', Why)
    ;   session_article(article(Title, _, _, _)),
        (   Command == rewrite
        ->  place_to_rewrite(F, Doc, Id, Place),
            Place = place(_, Old), without_links(Old, Plain), About = passage(Plain)
        ;   Command == evidence
        ->  Place = none,
            session_bib(Bib), bib_abstracts(Bib, Pairs), About = abstracts(Pairs)
        ;   Place = none, About = none
        ),
        doc_without_links(Doc, PlainDoc),
        ai_question(Command, PlainDoc, Title, Id, About, Question),
        title(Doc, Id, T),
        ai_command(Command, Text, _),
        string_concat("AI: ", Name, Text),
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
    ;   Result = article(Items0, Note)
    ->  article_places(Doc, Items0, Items),
        session_do(propose_all(Items), ok(New)),
        ( Position = At-text-C -> send(F, show_hit, hit(At, text, C, C)) ; true ),
        Items = [item(_, Title, _, _)|_],
        ( Note == "" -> Check = "" ; string_concat(". Check: ", Note, Check) ),
        format(string(Msg), "AI answer ready: \"~w\", in grey, not part of the article. \c
                             Right-click it to accept it~w", [Title, Check]),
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
    (   S0 \== end,
        (   sub_string(Text, S0, L0, _, Old) -> S = S0
        ;   once(sub_string(Text, S, L0, _, Old))
        )
    ->  L = L0, New = New0, Where = "the grey text replaces the selected one"
    ;   string_length(Text, S), L = 0,
        string_concat("\n\n", New0, New),
        (   S0 == end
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
    "Name, short description, author and licence"::
    ( get(F, hypered, about_dialog, D)
    -> send(D?frame, expose)
    ; new(D, dialog('About LogicalCompose')),
        new(_, partof_hyper(F, D, about_dialog, main_window)),
        send(D, append, label(name, 'LogicalCompose', font(helvetica, bold, 16))),
        send(D, append, label(description, 'An editor for people who write articles in LaTeX and want to\n\
settle the logic before the prose: a graph of the ideas and the\n\
text of the article, kept in step.')),
        send(D, append, label(author, 'Author: Marco Falda')),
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

kind_name(abstract,   'Abstract').
kind_name(section,    'Section').
kind_name(subsection, 'Subsection').
kind_name(text,       'Text').
kind_name(figure,     'Figure').
kind_name(table,      'Table').
kind_name(equation,   'Equation').

other_style(solid, dotted).
other_style(dotted, solid).

title(Doc, Id, T) :-
    doc_node(Doc, Id, node(_, _, T, _, _, _)),
    !.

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

load(F, File:name) :->
    catch(session_load(File), Error, true),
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

pdf(F) :->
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

compile_in_background(F, N, Tex, Doc, Dpi) :-
    tmp_file(logicalcompose, Files),
    make_directory(Files),
    catch(( compile_tex(Tex, Files, Result, logs(Log, BibLog)),
            log_problems(Tex, Log, BibLog, Problems) ),
          E,
          ( Result = exception(E), Problems = [] )),
    (   Result = ok(_),
        config(pdf, viewer, window),
        catch(pdf_pages(Files, Dpi, Pages), _, fail)
    ->  Last = last_pdf(Files, Dpi, Pages, Doc)
    ;   Last = none,
        delete_folder(Files)
    ),
    in_pce_thread(finish_compile(F, N, Doc, Result, Problems, Last)).

finish_compile(_, N, _, _, _, Last) :-      % the PDF of that project is in its folder
    \+ session_number(N),
    !,
    ( Last = last_pdf(Files, _, _, _) -> delete_folder(Files) ; true ).
finish_compile(F, _, Doc, Result, Problems, Last) :-
    (   Last = last_pdf(Files, Dpi, Pages, _)
    ->  new_last_pdf(Files, Dpi, Pages, Doc)
    ;   true
    ),
    (   object(F)
    ->  problems_compiled(Doc, Problems),
        send(F, compiled, Result),
        (   Last \== none
        ->  send(F, open_pdf_window)
        ;   Result = ok(Pdf)
        ->  open_pdf(Pdf)
        ;   true
        )
    ;   true
    ).

%   From Start to End, line K of Text

line_range(Text, K, Start, End) :-
    split_string(Text, "\n", "", Lines),
    length(Before, K),
    append(Before, _, Lines),
    append(Before0, [Line], Before),
    foldl(add_length, Before0, 0, Start),
    string_length(Line, L),
    End is Start+L.

add_length(Line, N0, N) :-
    string_length(Line, L),
    N is N0+L+1.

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

:- if(current_prolog_flag(windows, true)).
open_pdf(Pdf) :- catch(win_shell(open, Pdf), _, true).
:- else.
open_pdf(_).
:- endif.

:- pce_end_class(lc_frame).
