/*  LogicalCompose: which parts of a LaTeX text get a colour.

    One pass over the text, without XPCE. It is no parser: it knows only what
    is needed to tell commands, braces, formulas and comments apart.
*/
:- module(lc_syntax,
          [ syntax_parts/3          % +LaTeX, +Start, -Parts
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_links).

%!  syntax_parts(+LaTeX, +Start, -Parts)
%
%   Parts is a list of part(Style, From, Length), in order and without
%   overlaps. Style is command, brace, formula, comment or link, as in the .ini;
%   other text has none. Start is text or, for an equation, maths.

syntax_parts(Text, Start, Parts) :-
    string_codes(Text, Cs),
    ( Start == maths -> Stack = [maths(none)] ; Stack = [text(0)] ),
    scan(Cs, Stack, 0, Parts0),
    join(Parts0, Parts).

%   The stack says where we are: text(Depth), with Depth braces open since it
%   began, or maths(End), where End is what closes the formula.

scan([], _, _, []).
scan([C|Cs], Stack0, N0, Parts) :-
    token(C, Cs, Stack0, Rest, Len, Style, Stack),
    N is N0+Len,
    ( Style == none -> Parts = Parts1 ; Parts = [part(Style, N0, Len)|Parts1] ),
    scan(Rest, Stack, N, Parts1).

token(0'%, Cs, S, Rest, Len, comment, S) :-
    !,
    line_end(Cs, 1, Len, Rest).
token(0'@, Cs, S, Rest, Len, link, S) :-
    link_codes(_, _, Len, [0'@|Cs], Rest),
    !.
token(0'\\, Cs, S0, Rest, Len, Style, S) :-
    !,
    command(Cs, Name, Rest0, Len0),
    after_command(Name, Rest0, Len0, S0, Rest, Len, Style, S).
token(0'$, [0'$|Cs], S0, Cs, 2, formula, S) :-
    \+ S0 = [maths("$")|_],
    !,
    toggle("$$", S0, S).
token(0'$, Cs, S0, Cs, 1, formula, S) :-
    !,
    toggle("$", S0, S).
token(0'{, Cs, S0, Cs, 1, brace, S) :-
    !,
    ( S0 = [text(D0)|T] -> D is D0+1, S = [text(D)|T] ; S = S0 ).
token(0'}, Cs, S0, Cs, 1, brace, S) :-
    !,
    (   S0 = [text(1), M|T], M = maths(_)
    ->  S = [M|T]                           % end of a \text{...}
    ;   S0 = [text(D0)|T], D0 > 0
    ->  D is D0-1, S = [text(D)|T]
    ;   S = S0
    ).
token(_, Cs, S, Cs, 1, Style, S) :-
    ( S = [maths(_)|_] -> Style = formula ; Style = none ).

toggle(End, [maths(End)|S], S) :- S \== [], !.
toggle(End, S, [maths(End)|S]).

%   Name is a string, without the backslash

command([C|Cs], Name, Rest, Len) :-
    letter(C),
    !,
    letters(Cs, Ls, Rest),
    string_codes(Name, [C|Ls]),
    string_length(Name, L),
    Len is L+1.
command([C|Cs], Name, Cs, 2) :-
    !,
    string_codes(Name, [C]).
command([], "", [], 1).

letters([C|Cs], [C|Ls], Rest) :- letter(C), !, letters(Cs, Ls, Rest).
letters(Rest, [], Rest).

letter(C) :- C < 128, code_type(C, alpha), C \== 0'_.

after_command("(", R, L, S, R, L, formula, [maths(")")|S]) :- !.
after_command("[", R, L, S, R, L, formula, [maths("]")|S]) :- !.
after_command(End, R, L, [maths(End)|S], R, L, formula, S) :- S \== [], !.
after_command("begin", R, L, S, R, L, command, [text(0),maths(Env)|S]) :-   % its name first
    environment(R, Env),
    maths_environment(Env),
    !.
after_command("end", R, L, [maths(Env)|S], R, L, command, S) :-
    S \== [],
    environment(R, Env),
    !.
after_command(Name, R, L, S, R, L, command, [text(0)|S]) :-
    S = [maths(_)|_],
    text_command(Name),
    R = [0'{|_],
    !.
after_command(_, R, L, S, R, L, command, S).

environment([0'{|Cs], Env) :-
    append(Name, [0'}|_], Cs),
    !,
    string_codes(Env, Name).

maths_environment(Env) :-
    ( string_concat(Name, "*", Env) -> true ; Name = Env ),
    memberchk(Name, ["equation", "align", "alignat", "flalign", "gather",
                     "multline", "eqnarray", "displaymath", "math"]).

text_command("text").
text_command("mbox").
text_command("textrm").
text_command("textit").
text_command("textbf").
text_command("intertext").

line_end([0'\n|Cs], N, N, [0'\n|Cs]) :- !.
line_end([], N, N, []).
line_end([_|Cs], N0, N, Rest) :- N1 is N0+1, line_end(Cs, N1, N, Rest).

%   Parts of one style that touch become one

join([part(S, A, L1), part(S, B, L2)|T], Parts) :-
    B =:= A+L1,
    !,
    L is L1+L2,
    join([part(S, A, L)|T], Parts).
join([P|T], [P|Parts]) :- !, join(T, Parts).
join([], []).
