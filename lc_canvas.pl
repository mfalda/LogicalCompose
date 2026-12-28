/*  LogicalCompose: the graph of the ideas, its nodes and arrows, and the
    display helpers shared by the other parts of the window.
*/
:- module(lc_canvas,
          [ px/2,
            from_px/2,
            panel_size/3,
            node_colour/2,
            title_font/2,
            kind_name/2,
            title/3,
            idea_name/3,
            idea_variables/3,
            variable_line/2,
            note_lines/2,
            tints/1,
            new_tints/2,
            links/6,
            popup_key/2,
            popup_step/2,
            delete_folder/1
          ]).
:- encoding(utf8).
:- use_module(library(pce)).
:- use_module(library(hyper)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(broadcast)).
:- use_module(library(filesex)).
:- use_module(lc_model).
:- use_module(lc_session).
:- use_module(lc_config).
:- use_module(lc_links).
:- use_module(lc_popup).
:- use_module(lc_problems).
:- use_module(lc_refs).
:- use_module(lc_variables).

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
    send(N, fit_height).

fit_height(N) :->
    get(N, member, title, T),
    get(T, height, H0),
    px(40, Min), px(10, Pad), px(5, SX), px(22, SY0),
    HT is max(Min, H0+Pad),
    findall(G, ( member(Name, [variables, note]), get(N, member, Name, G) ), Signs),
    foldl(place_sign(SX), Signs, SY0, SY),
    ( Signs = [_, _|_] -> px(2, End), H is max(HT, SY+End) ; H = HT ),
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
    ( Values == @nil
    -> true
    ; px(5, X), px(22, Y),
      send(N, display, new(T, text('x=')), point(X, Y)),
      send(T, name, variables),
      send(T, background, '#dbe7f5'),
      send(T, colour, '#1f5fa8'),
      send(T, help_message, tag, Values)
    ),
    send(N, fit_height).

note(N, Note:string*) :->
    "Under the number, a sign to click if the idea has a note"::
    ( get(N, member, note, Old) -> send(Old, destroy) ; true ),
    ( Note == @nil
    -> true
    ; px(5, X), px(22, Y),
      send(N, display, new(T, text(' n ')), point(X, Y)),
      send(T, name, note),
      send(T, background, '#fff3b0'),
      send(T, colour, '#5c4500'),
      send(T, help_message, tag, Note)
    ),
    send(N, fit_height).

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
    ( get(N, member, variables, V)
    -> send(V, colour, '#b8b8b8'), send(V, background, '#fafafa')
    ; true
    ),
    ( get(N, member, note, Nt)
    -> send(Nt, colour, '#b8b8b8'), send(Nt, background, '#fafafa')
    ; true
    ).

event(N, Ev:event) :->
    ( send(Ev, is_a, ms_left_down),
      get(N, member, variables, V),
      send(Ev, inside, V)
    -> send(N?frame, edit_variables, N?ident)
    ; send(Ev, is_a, ms_left_down),
      get(N, member, note, Nt),
      send(Ev, inside, Nt)
    -> send(N?frame, edit_note, N?ident)
    ; send(@lc_node_double_click, event, Ev)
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
    send(G?line, texture, Texture),
    style_colour(Style, G?line).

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
style_link(dotted, @lc_relation, dashed).

%   A broken line is too faint without a colour and a wider line

style_colour(solid, Line) :-
    send(Line, colour, @default).
style_colour(dotted, Line) :-
    config(colours, dotted, Colour),
    send(Line, colour, Colour).


:- pce_begin_class(lc_arrow, connection, "Solid: precedence; dotted: other relation").

variable(style, {solid,dotted}, get, "Style in the document").

initialise(C, From:lc_node, To:lc_node, Style:{solid,dotted}) :->
    style_link(Style, Link, Texture),
    send_super(C, initialise, From, To, Link),
    send(C, slot, style, Style),
    send(C, texture, Texture),
    style_colour(Style, C),
    ( Style == dotted -> send(C, pen, 2) ; true ),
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

%   Keys that work on the list while it is open. Return does not start a new
%   paragraph then.

popup_key(Ev, Action) :-
    (   object(Ev) -> get(Ev, id, Id) ; Id = Ev ),
    popup_id(Id, Action).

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
    forall(member(Id, Ids),
           ( send(P, show_variables, Doc, Id),
             send(P, show_note, Doc, Id) )),
    send(P, slot, tints, []),               % the new nodes have no border
    send(P, show_tints),
    keep_in_sight(P, Pos),
    send(P, mark_selection).

retitle(P, Doc:prolog, Id:int) :->
    node_name(Doc, Id, T),
    get(P, node, Id, N),
    send(N, title, T),
    send(P, show_variables, Doc, Id),
    send(P, show_note, Doc, Id),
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

show_note(P, Doc:prolog, Id:int) :->
    "A sign on the node, if the idea has a note"::
    get(P, node, Id, N),
    ( node_note(Doc, Id, Text)
    -> note_lines(Text, Lines),
       send(N, note, Lines)
    ; send(N, note, @nil)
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

node_size(P, Id, Id-size(W, H)) :-
    get(P, node, Id, N),
    get(N, width, PW), get(N, height, PH),
    from_px(PW, W), from_px(PH, H).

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

delete_folder(Dir) :-
    catch(delete_directory_and_contents(Dir), _, true).

place_sign(X, G, Y0, Y) :-
    send(G, position, point(X, Y0)),
    get(G, height, GH),
    px(2, Gap),
    Y is Y0+GH+Gap.

note_lines(Note, Lines) :-
    split_string(Note, "\n", "\r", Paragraphs),
    maplist(wrap_paragraph(64), Paragraphs, Wrapped),
    atomic_list_concat(Wrapped, '\n', Lines).

wrap_paragraph(Width, Paragraph, Line) :-
    split_string(Paragraph, " ", " \t", Words),
    ( Words == [""]
    -> Line = ''
    ; lines(Words, Width, Ls),
      atomic_list_concat(Ls, '\n', Line)
    ).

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

kind_name(abstract,   'Abstract').
kind_name(section,    'Section').
kind_name(subsection, 'Subsection').
kind_name(text,       'Text').
kind_name(figure,     'Figure').
kind_name(table,      'Table').
kind_name(equation,   'Equation').

title(Doc, Id, T) :-
    doc_node(Doc, Id, node(_, _, T, _, _, _)),
    !.
