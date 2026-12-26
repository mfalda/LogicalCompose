/*  LogicalCompose: what to suggest at the caret, and what to insert.

    It does not depend on XPCE. A suggestion is choice(Label, Insert, Back):
    the text shown, the text that replaces what was typed, and how many
    characters the caret goes back afterwards.
*/
:- module(lc_complete,
          [ completion_context/2,   % +TextBeforeCaret, -Context
            context_length/2,       % +Context, -Characters
            choices/3,              % +Context, +Refs, -Choices
            key_context/2,          % +Context, -Fragment
            link_context/1,         % +Context
            link_rest/4             % +Context, +AfterCaret, -Length, -Number
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_bib).
:- use_module(lc_refs).
:- use_module(lc_config).
:- use_module(lc_variables).

%!  completion_context(+Before, -Context) is semidet.
%   Before is the paragraph up to the caret. Context is cite(Fragment), while
%   typing a key in \cite{...}, \citep[...]{...} and similar commands,
%   ref(Fragment), while typing a label in \ref{...}, \eqref{...} etc., or
%   command(Fragment) while typing a command, without the backslash. Fragment
%   may also be "begin{" and the start of a name.
%
%   In a link to another idea, @{label}{number}, it is link_label(Fragment,
%   Length) in the first braces, with the characters typed so far, and
%   link_number(Label, Fragment) in the second. The "@" is enough to start one,
%   but not inside a word, such as an e-mail address, or after "{", as in the
%   columns of a table.

completion_context(Before, Context) :-
    string_codes(Before, Cs),
    reverse(Cs, Rev),
    (   command_context(Rev, Context) -> true
    ;   once(sub_string(Before, _, _, _, "@")),
        append(RevTail, [0'@|Rev1], Rev),
        !,
        reverse(RevTail, Tail),
        link(Tail, Rev1, Context)
    ).

link([], Rev, link_label("", 1)) :- link_may_start(Rev).
link([0'{|Cs], Rev, Context) :-
    (   \+ memberchk(0'}, Cs)
    ->  link_may_start(Rev),
        string_codes(Fragment, Cs),
        length(Cs, L), Len is L+2,
        Context = link_label(Fragment, Len)
    ;   append(Label, [0'}, 0'{|Fs], Cs),
        \+ ( member(C, Fs), memberchk(C, `{}`) )
    ->  string_codes(Word, Label),
        string_codes(Fragment, Fs),
        Context = link_number(Word, Fragment)
    ).

link_may_start([]).
link_may_start([C|_]) :- memberchk(C, ` \t~.,;:!?)`).

command_context(Rev, Context) :-
    append(RevTail, [0'\\|Rev1], Rev),      % the last backslash first: the others
    even_backslashes(Rev1),                 % may have it in their brackets.
    reverse(RevTail, Tail),                 % "\\" is a line break
    phrase(context(Context), Tail),
    !.

even_backslashes([0'\\|Cs]) :-
    !,
    Cs = [0'\\|Cs1],
    even_backslashes(Cs1).
even_backslashes(_).

context(command(Fragment)) -->
    letters(Name),
    (   []
    ;   { Name == `begin` }, "{", letters(Env)
    ),
    end,
    !,
    { (   var(Env) -> Codes = Name ; append([`begin{`, Env], Codes) ),
      string_codes(Fragment, Codes) }.
context(Context) -->
    letters(Name),
    { string_codes(NS0, Name),
      string_lower(NS0, NS),
      (   ref_command(NS)
      ->  Context = ref(Fragment)
      ;   once(sub_string(NS, _, _, _, "cite")),
          Context = cite(Fragment)
      ) },
    ( "*" -> [] ; [] ), options, "{",
    rest(Codes),
    { \+ memberchk(0'}, Codes), \+ memberchk(0'\\, Codes),
      string_codes(S, Codes),
      split_string(S, ",", "", Keys),
      last(Keys, F0),
      trim_left(F0, Fragment) }.

letters([C|Cs]) --> [C], { code_type(C, alpha), C < 128 }, !, letters(Cs).
letters([]) --> [].

options --> "[", !, until_bracket, options.
options --> [].

until_bracket --> "]", !.
until_bracket --> [_], until_bracket.

rest(Codes, Codes, []).

end([], []).

trim_left(S0, S) :-
    (   string_concat(" ", S1, S0) -> trim_left(S1, S) ; S = S0 ).

%!  context_length(+Context, -N)
%   Characters before the caret that the choice replaces

context_length(cite(F), N) :- string_length(F, N).
context_length(ref(F), N) :- string_length(F, N).
context_length(command(F), N) :- string_length(F, N0), N is N0+1.
context_length(link_label(_, N), N).
context_length(link_number(_, F), N) :- string_length(F, N).

link_context(link_label(_, _)).
link_context(link_number(_, _)).

%!  link_rest(+Context, +After, -Length, -Number)
%   Characters after the caret that belong to the same link, and the number there

link_rest(link_label(_, 1), _, 0, "") :- !.       % only the "@"
link_rest(link_label(_, _), After, Len, Number) :-
    string_codes(After, Cs),
    append(Label, [0'}|Cs1], Cs),
    \+ ( member(C, Label), memberchk(C, `{@\n`) ),
    ( Cs1 = [0'{|Cs2] -> true ; Label == [], Cs2 = none ),
    !,
    length(Label, L1),
    (   Cs2 == none
    ->  Len is L1+1, Number = ""
    ;   up_to_brace(Cs2, Ds, L2),
        Len is L1+2+L2,
        string_codes(Number, Ds)
    ).
link_rest(link_label(_, _), _, 0, "").
link_rest(link_number(_, _), After, Len, "") :-
    string_codes(After, Cs),
    up_to_brace(Cs, _, Len).

up_to_brace(Cs, Ds, Len) :-
    append(Ds, Rest, Cs),
    \+ ( Rest = [D|_], code_type(D, digit) ),
    !,
    length(Ds, L),
    ( Rest = [0'}|_] -> Len is L+1 ; Len = L ).

%!  key_context(+Context, -Fragment) is semidet.
%   The argument of a command, closed by a brace

key_context(cite(F), F).
key_context(ref(F), F).

%!  choices(+Context, +Refs, -Choices)
%   Refs come from the .bib file for cite(_), from ref_targets/2 for ref(_), and
%   are the author's variables for command(_). For the links they come from
%   link_labels/1 and link_ideas/5, with idea(Number, Name, Note).

choices(cite(Fragment), Refs, Choices) :-
    search_words(Fragment, Words),
    include(ref_matches(Words), Refs, Found),
    maplist(cite_choice, Found, Choices).

choices(ref(Fragment), Targets, Choices) :-
    search_words(Fragment, Words),
    findall(choice(Label, Name, 0),
            ( member(target(Name, What, Title), Targets),
              format(string(Label), "~w   ~w: ~w", [Name, What, Title]),
              search_words(Label, Found0),
              atomic_list_concat(Found0, ' ', Found),
              forall(member(W, Words), once(sub_atom(Found, _, _, _, W))) ),
            Choices).

choices(link_label(Fragment, _), Labels, Choices) :-
    search_words(Fragment, Words),
    findall(choice(Shown, Insert, 1),
            ( (   member(label(Word, Label, Style), Labels),
                  search_words(Word, Found0),
                  atomic_list_concat(Found0, ' ', Found),
                  forall(member(W, Words), once(sub_atom(Found, _, _, _, W))),
                  (   Word == Label
                  ->  format(string(Shown), "~w   ~w arrow", [Word, Style])
                  ;   format(string(Shown), "~w   ~w arrow, \"~w\"", [Word, Style, Label])
                  )
              ;   Words == [], Word = "", Shown = "(no label)"
              ),
              format(string(Insert), "@{~w}{}", [Word]) ),
            Choices).

%   By the first digits, or by some words of the title

choices(link_number(_, Fragment), Ideas, Choices) :-
    split_string(Fragment, "", " ", [Typed]),
    search_words(Fragment, Words),
    findall(choice(Shown, Number, 0),
            ( member(idea(N, Name, Note), Ideas),
              number_string(N, Number),
              (   catch(number_string(_, Typed), _, fail)
              ->  string_concat(Typed, _, Number)
              ;   search_words(Name, Found0),
                  atomic_list_concat(Found0, ' ', Found),
                  forall(member(W, Words), once(sub_atom(Found, _, _, _, W)))
              ),
              link_note(Note, Tail),
              format(string(Shown), "~w   ~w~w", [N, Name, Tail]) ),
            Choices).

%   Commands that start with the fragment, or environments whose name does.
%   Those with the same capitals come first: \gamma and \Gamma both exist.
%   There is nothing to suggest if the command is already complete. The author's
%   variables come before the commands of LaTeX.

choices(command(Fragment), Variables, Choices) :-
    latex_commands(Commands0),
    variable_commands(Variables, Own),
    append(Own, Commands0, Commands),
    include(starts(Fragment), Commands, Same),
    string_lower(Fragment, Lower),
    include(starts_any_case(Lower), Commands, Any),
    subtract(Any, Same, Others),
    append(Same, Others, Found),
    maplist(command_choice, Found, Choices0),
    string_concat("\\", Fragment, Typed),
    (   Choices0 = [choice(_, Typed, 0)] -> Choices = [] ; Choices = Choices0 ).

link_note(none, "").
link_note(cycle, "   (would close a cycle)").
link_note(linked, "   (has an arrow)").

cite_choice(Ref, choice(Label, Key, 0)) :-
    Ref = ref(Key, _, _, _, _),
    ref_label(Ref, Label).

starts(Fragment, command(Template, _)) :-
    start_of(Template, Start),
    string_concat(Fragment, _, Start),
    !.

starts_any_case(Fragment, command(Template, _)) :-
    start_of(Template, Start),
    string_lower(Start, Lower),
    string_concat(Fragment, _, Lower),
    !.

start_of(Template, Start) :-
    string_concat("\\", Start0, Template),
    (   Start = Start0
    ;   string_concat("begin{", Start, Start0)
    ).

command_choice(command(Template, Description), choice(Label, Insert, Back)) :-
    split_text(Template, "<nl>", Lines),
    Lines = [First|More],
    atomic_list_concat(Lines, '\n', Text),
    split_text(Text, "<>", Parts),
    atomic_list_concat(Parts, Insert0),
    atom_string(Insert0, Insert),
    (   Parts = [Before,_|_]                % the caret goes to the first <>
    ->  string_length(Insert, N), string_length(Before, N1), Back is N-N1
    ;   Back = 0
    ),
    split_text(First, "<>", Shown0),
    atomic_list_concat(Shown0, Shown),
    (   More == [] -> Dots = "" ; Dots = " ..." ),
    format(string(Label), "~w~w   ~w", [Shown, Dots, Description]).

split_text(Text, Sep, Parts) :-
    atomic_list_concat(Atoms, Sep, Text),
    maplist(atom_string, Atoms, Parts).
