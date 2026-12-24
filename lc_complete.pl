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

%!  completion_context(+Before, -Context) is semidet.
%   Before is the paragraph up to the caret. Context is cite(Fragment), while
%   typing a key in \cite{...}, \citep[...]{...} and similar commands.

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

trim_left(S0, S) :-
    (   string_concat(" ", S1, S0) -> trim_left(S1, S) ; S = S0 ).

%!  context_length(+Context, -N)
%   Characters before the caret that the choice replaces

context_length(cite(F), N) :- string_length(F, N).

%!  choices(+Context, +Refs, -Choices)

choices(cite(Fragment), Refs, Choices) :-
    search_words(Fragment, Words),
    include(ref_matches(Words), Refs, Found),
    maplist(cite_choice, Found, Choices).

cite_choice(Ref, choice(Label, Key, 0)) :-
    Ref = ref(Key, _, _, _, _),
    ref_label(Ref, Label).
