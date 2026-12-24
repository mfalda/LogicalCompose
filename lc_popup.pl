/*  LogicalCompose: a list of suggestions next to the caret.

    The list is drawn in the same window as the text boxes, not in a window of
    its own, so the keyboard stays in the box where the user is typing.
*/
:- module(lc_popup, []).
:- use_module(library(pce)).
:- use_module(library(lists)).
:- use_module(library(apply)).

:- pce_begin_class(lc_popup, list_browser, "Suggestions for an editor").

variable(editor,  graphical, get, "Where the choice goes").
variable(choices, prolog, get, "List of choice(Label, Insert, Back)").
variable(current, int := 1, get, "Highlighted line, from 1; 0 if none").

initialise(L, E:graphical, Choices:prolog, Columns:int, MaxRows:[int]) :->
    length(Choices, N),
    ( MaxRows == @default -> Max = 8 ; Max = MaxRows ),
    Rows is min(Max, N),
    send_super(L, initialise, @default, Columns, Rows),
    send(L, slot, editor, E),
    send(L, slot, choices, Choices),
    forall(nth1(I, Choices, choice(Label, _, _)),
           send(L?dict, append, dict_item(I, Label))),
    send(L, select_message, message(L, clicked, @arg1?key)),
    send(L, go, 0).

%   XPCE (11.0.4) remembers the last line drawn by any list, also after that
%   list is gone, and may then crash while drawing another one. ->clear makes
%   it forget.

unlink(L) :->
    send(L, clear),
    send_super(L, unlink).

'_wants_keyboard_focus'(_L) :->
    "The keyboard stays in the editor"::
    fail.

%   A list asks for the keyboard when it is clicked. The editor would lose it
%   and close the list while the click is still being handled: a crash.

keyboard_focus(_L, _Val:[bool]) :->
    true.

go(L, Step:int) :->
    "Highlight the line Step lines below, stopping at the ends"::
    get(L, current, I0),
    get(L, choices, Choices),
    length(Choices, N),
    I is max(1, min(N, I0+Step)),
    send(L, slot, current, I),
    get(L, member, I, Item),
    send(L, selection, Item),
    send(L, normalise, Item).

unmark(L) :->
    "Highlight nothing until an arrow key is pressed"::
    send(L, slot, current, 0),
    send(L, selection, @nil).

clicked(L, I:int) :->
    "Choose once the click has been handled: choosing destroys the list"::
    send(L, slot, current, I),
    in_pce_thread(choose_clicked(L)).

choose(L) :->
    get(L, choices, Choices),
    get(L, current, I),
    nth1(I, Choices, Choice),
    get(L, editor, E),
    send(E, insert_choice, Choice).

:- pce_end_class(lc_popup).

choose_clicked(L) :-
    (   object(L) -> send(L, choose) ; true ).
