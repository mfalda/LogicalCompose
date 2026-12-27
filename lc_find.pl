/*  LogicalCompose: find and replace in the titles and texts of all the ideas.

    The dialog follows editor_find_dialog, which comes with XPCE but works on
    a single editor, and searches with the same class regex. The text to find
    is always taken literally.
*/
:- module(lc_find,
          [ find_hits/4,            % +Doc, +Regex, -Hits, +Max
            find_regex/4,           % +Text, +MatchCase, +WholeWords, -Regex
            replace_hits/5          % +Doc, +Hits, +New, -Changes, -Count
          ]).
:- use_module(library(pce)).
:- use_module(library(hyper)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(solution_sequences)).
:- use_module(lc_model).
:- use_module(lc_refs).
:- use_module(lc_session).

%!  find_regex(+Text, +MatchCase:bool, +WholeWords:bool, -Regex)
%   "\y" is the limit of a word in these regular expressions. It is of no use
%   next to a character that is not part of a word, such as the "\" of \cite.

find_regex(Text, Case, Whole, Re) :-
    get(new(regex), quote, Text, Quoted0),
    get(Quoted0, value, Quoted),
    string_codes(Text, Cs),
    Cs = [First|_],
    last(Cs, Last),
    limit(Whole, First, L1),
    limit(Whole, Last, L2),
    atomic_list_concat([L1, Quoted, L2], Pattern),
    new(Re, regex(Pattern, Case, @default, @on)).

limit(@on, C, '\\y') :- code_type(C, csym), !.
limit(_, _, '').

%!  find_hits(+Doc, +Regex, -Hits, +Max)
%   Hits is a list, in text order, of hit(Id, Field, Start, End), where Field
%   is title or text

find_hits(Doc, Re, Hits, Max) :-
    doc_order(Doc, Ids),
    findall(hit(Id, Field, S, E),
            limit(Max,
                  ( member(Id, Ids),
                    field(Doc, Id, Field, Text),
                    text_hits(Re, Text, Places),
                    member(S-E, Places) )),
            Hits).

field(Doc, Id, title, T) :- doc_node(Doc, Id, node(_, _, T, _, _, _)).
field(Doc, Id, text, T)  :- doc_node(Doc, Id, node(_, _, _, T, _, _)).

text_hits(Re, Text, Places) :-
    new(S, string('%s', Text)),
    places(Re, S, 0, Places),
    free(S).

places(Re, S, From, [B-E|Ps]) :-
    get(Re, search, S, From, B),
    get(Re, register_end, E),
    E > B,
    !,
    places(Re, S, E, Ps).
places(_, _, _, []).

%!  replace_hits(+Doc, +Hits, +New, -Changes, -Count)
%   Changes is a list of Id-(Title-Text) for session_do(replace(Changes), _)

replace_hits(Doc, Hits, New, Changes, Count) :-
    length(Hits, Count),
    findall(Id, member(hit(Id, _, _, _), Hits), Ids0),
    sort(Ids0, Ids),
    maplist(change(Doc, Hits, New), Ids, Changes).

change(Doc, Hits, New, Id, Id-(Title-Text)) :-
    doc_node(Doc, Id, node(_, _, Title0, Text0, _, _)),
    splice(Hits, Id, title, Title0, New, Title),
    splice(Hits, Id, text, Text0, New, Text).

splice(Hits, Id, Field, Text0, New, Text) :-
    findall(S-E, member(hit(Id, Field, S, E), Hits), Places),
    pieces(Places, 0, Text0, New, Pieces),
    atomics_to_string(Pieces, Text).

pieces([], From, T, _, [Rest]) :-
    sub_string(T, From, _, 0, Rest).
pieces([S-E|Ps], From, T, New, [Before, New|More]) :-
    N is S-From,
    sub_string(T, From, N, _, Before),
    pieces(Ps, E, T, New, More).


                /*******************************
                *            DIALOG            *
                *******************************/

:- pce_global(@lc_find_history, new(chain)).

:- pce_begin_class(lc_find_dialog, dialog, "Find and replace in all the texts").

variable(at, prolog := none, get, "Last place found").

initialise(D, F:frame, Find:[char_array]) :->
    send_super(D, initialise, 'Find and replace'),
    new(_, partof_hyper(F, D, find_dialog, owner)),
    send(D, transient_for, F),
    send(D, append, new(TI, text_item(find))),
    send(TI, label, 'Find:'),
    send(TI, length, 40),
    send(TI, value_set, @lc_find_history),
    (   Find \== @default
    ->  send(TI, selection, Find)
    ;   get(@lc_find_history, head, Last)
    ->  send(TI, selection, Last)
    ;   true
    ),
    send(D, append, new(RI, text_item(replace))),
    send(RI, label, 'Replace with:'),
    send(RI, length, 40),
    send(D, append, new(M, menu(options, marked, @nil))),
    send(M, multiple_selection, @on),
    send(M, show_label, @off),
    send(M, append, menu_item(match_case, @default, 'Match case')),
    send(M, append, menu_item(whole_words, @default, 'Whole words')),
    forall(member(Name-Label, [ next-'Find next', replace-'Replace',
                                replace_all-'Replace all', close-'Close' ]),
           ( send(D, append, new(B, button(Name, message(D, Name)))),
             send(B, label, Label) )),
    send(D, default_button, next),
    send(D, append,
         new(L, label(reporter, 'In titles and texts, from the cursor on')), next_row),
    send(L, alignment, left),
    send(D, resize_message, @nil).

event(D, Ev:event) :->
    "Escape closes, F3 is Find next"::
    (   get(Ev, id, Id),
        memberchk(Id-Method, [27-close, f3-next])
    ->  send(D, Method)
    ;   send_super(D, event, Ev)
    ).

close(D) :->
    send(D, destroy).

owner(D, F:frame) :<-
    get(D, hypered, owner, F).

value(D, Name:name, Text:prolog) :<-
    get(D, member, Name, TI),
    get(TI, selection, V0),
    (   object(V0) -> get(V0, value, V) ; V = V0 ),
    text_to_string(V, Text).

hits(D, Hits:prolog) :<-
    "All the places; fails, and says why, if there are none"::
    get(D, value, find, Text),
    (   Text == ""
    ->  send(D, report, warning, 'Write what to find'),
        fail
    ;   true
    ),
    send(@lc_find_history, delete_all, Text),
    send(@lc_find_history, prepend, Text),
    get(D, member, options, M),
    get(M, selected, match_case, Case),
    get(M, selected, whole_words, Whole),
    find_regex(Text, Case, Whole, Re),
    send(D?owner, commit),
    session_doc(Doc),
    find_hits(Doc, Re, Hits, inf),
    (   Hits == []
    ->  send(D, slot, at, none),
        send(D, report, warning, 'Not found'),
        fail
    ;   true
    ).

next(D) :->
    "Go to the first place after the cursor, or after the last one found"::
    (   get(D, hits, Hits)
    ->  (   get(D?owner, find_position, From0), From0 \== none
        ->  From = From0
        ;   get(D, at, hit(Id0, Field0, _, E0))
        ->  From = Id0-Field0-E0
        ;   From = none
        ),
        session_doc(Doc),
        doc_order(Doc, Ids),
        (   From \== none,
            position(Ids, From, P0),
            nth1(N, Hits, Hit),
            Hit = hit(Id, Field, S, _),
            position(Ids, Id-Field-S, P),
            P @>= P0
        ->  true
        ;   Hits = [Hit|_], N = 1
        ),
        send(D, slot, at, Hit),
        send(D?owner, show_hit, Hit),
        length(Hits, Total),
        send(D, report, status, '%d of %d', N, Total)
    ;   true
    ).

%   Comparable with @>= : place of the idea, title before text, offset

position(Ids, Id-Field-Offset, p(N, F, Offset)) :-
    nth1(N, Ids, Id),
    !,
    ( Field == title -> F = 0 ; F = 1 ).

replace(D) :->
    "Replace the place found, then go to the next one"::
    (   get(D, hits, Hits)
    ->  (   get(D, at, Hit),
            memberchk(Hit, Hits),
            get(D, value, replace, New)
        ->  send(D, change, [Hit], New),
            Hit = hit(Id, Field, S, _),
            string_length(New, L),
            E is S+L,
            send(D, slot, at, hit(Id, Field, S, E)),
            send(D?owner, forget_cursor)
        ;   true                            % nothing found yet, or changed
        ),
        send(D, next)
    ;   true
    ).

replace_all(D) :->
    (   get(D, hits, Hits)
    ->  get(D, value, replace, New),
        send(D, slot, at, none),
        send(D, change, Hits, New)
    ;   true
    ).

change(D, Hits:prolog, New:prolog) :->
    "One Undo step. Say if a reference is left without its label"::
    session_doc(Doc0),
    replace_hits(Doc0, Hits, New, Changes, Count),
    session_do(replace(Changes), _),
    session_doc(Doc),
    length(Changes, Ideas),
    doc_refs(Doc0, _, Problems0),
    doc_refs(Doc, _, Problems),
    (   member(P, Problems),
        P = undefined(_, Label),
        \+ memberchk(P, Problems0)
    ->  send(D, report, warning,
             '%d replaced, but no %slabel{%s} exists now. Undo with Ctrl+Z in the main window',
             Count, '\\', Label)
    ;   send(D, report, status, '%d replaced in %d ideas', Count, Ideas)
    ).

:- pce_end_class(lc_find_dialog).
