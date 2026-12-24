/*  LogicalCompose: what to suggest at the caret, and what to insert.

    It does not depend on XPCE. A suggestion is choice(Label, Insert, Back):
    the text shown, the text that replaces what was typed, and how many
    characters the caret goes back afterwards.
*/
:- module(lc_complete,
          [ completion_context/2,   % +TextBeforeCaret, -Context
            context_length/2,       % +Context, -Characters
            choices/3               % +Context, +Refs, -Choices
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_bib).
:- use_module(lc_config).

%!  completion_context(+Before, -Context) is semidet.
%   Before is the paragraph up to the caret. Context is cite(Fragment), while
%   typing a key in \cite{...}, \citep[...]{...} and similar commands, or
%   command(Fragment) while typing a command, without the backslash. Fragment
%   may also be "begin{" and the start of a name.

completion_context(Before, Context) :-
    string_codes(Before, Cs),
    reverse(Cs, Rev),
    append(RevTail, [0'\\|Rev1], Rev),      % the last backslash
    !,
    even_backslashes(Rev1),                 % "\\" is a line break
    reverse(RevTail, Tail),
    phrase(context(Context), Tail).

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
context(cite(Fragment)) -->
    letters(Name),
    { string_codes(NS, Name),
      once(sub_string(NS, _, _, _, "cite")) },
    ( "*" -> [] ; [] ), options, "{",
    rest(Codes),
    { \+ memberchk(0'}, Codes),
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
context_length(command(F), N) :- string_length(F, N0), N is N0+1.

%!  choices(+Context, +Refs, -Choices)

choices(cite(Fragment), Refs, Choices) :-
    search_words(Fragment, Words),
    include(ref_matches(Words), Refs, Found),
    maplist(cite_choice, Found, Choices).

%   Commands that start with the fragment, or environments whose name does.
%   Those with the same capitals come first: \gamma and \Gamma both exist.
%   There is nothing to suggest if the command is already complete.

choices(command(Fragment), _, Choices) :-
    latex_commands(Commands),
    include(starts(Fragment), Commands, Same),
    string_lower(Fragment, Lower),
    include(starts_any_case(Lower), Commands, Any),
    subtract(Any, Same, Others),
    append(Same, Others, Found),
    maplist(command_choice, Found, Choices0),
    string_concat("\\", Fragment, Typed),
    (   Choices0 = [choice(_, Typed, 0)] -> Choices = [] ; Choices = Choices0 ).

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
