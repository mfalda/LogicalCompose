/*  LogicalCompose: variables, that is commands defined by the author.

    A variable is variable(Name, Arguments, Definition): Name is a string,
    without the backslash, Arguments a number from 0 to 9 and Definition a
    string in LaTeX. In the .tex it is a \newcommand, after the preamble file.

    LaTeX drops the blanks after a command without arguments. The program
    therefore suggests \name{} and warns about a \name followed by a blank.
    The package xspace would hide the matter, but it breaks a variable used as
    a length or in a file name. This module does not depend on XPCE.
*/
:- module(lc_variables,
          [ variables_tex/2,        % +Variables, -String
            variable_problem/5,     % +Variable, +Old, +Variables, +Preamble, -Message
            variables_used/3,       % +Variables, +Text, -Used
            variables_behind/3,     % +Variables, +Text, -Used, also in definitions
            rename_in/4,            % +Old, +New, +Text0, -Text
            value_in/4,             % +Name, +Value, +Text0, -Text
            lost_blank/4,           % +Variables, +Kind, +Text, -Name
            variable_commands/2     % +Variables, -Commands, as latex_commands/1
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(ugraphs)).
:- use_module(lc_config).
:- use_module(lc_refs).
:- use_module(lc_syntax).

%!  variables_tex(+Variables, -S)

variables_tex(Variables, S) :-
    maplist(variable_tex, Variables, Lines),
    atomics_to_string(Lines, S).

variable_tex(variable(Name, N, Def), Line) :-
    ( N =:= 0 -> Args = "" ; format(string(Args), "[~d]", [N]) ),
    format(string(Line), "\\newcommand{\\~w}~w{~w}~n", [Name, Args, Def]).

%!  variable_commands(+Variables, -Commands)
%   To suggest them: "<>" is where the caret goes

variable_commands(Variables, Commands) :-
    maplist(variable_command, Variables, Commands).

variable_command(variable(Name, N, Def), command(Template, Def)) :-
    (   N =:= 0
    ->  Args = "{}"
    ;   findall("{<>}", between(1, N, _), As),
        atomics_to_string(As, Args)
    ),
    format(string(Template), "\\~w~w", [Name, Args]).


                /*******************************
                *         DEFINITIONS          *
                *******************************/

%!  variable_problem(+Variable, +Old, +Variables, +Preamble, -Message) is semidet.
%
%   Why Variable cannot take the place of the one called Old, or be added if Old
%   is none. Not every command of every package is known here: for the others,
%   \newcommand makes LaTeX stop and say so, rather than change its meaning.

variable_problem(variable(Name, N, Def), Old, Variables, Preamble, Message) :-
    problem(Name, N, Def, Old, Variables, Preamble, Message),
    !.

problem("", _, _, _, _, _, "Write a name").
problem(Name, _, _, _, _, _, "Only the letters from a to z in a name, small or capital: LaTeX allows no digits, spaces or accents") :-
    string_codes(Name, Cs),
    \+ maplist(letter, Cs).
problem(Name, _, _, _, _, _, "LaTeX keeps the names that start with \"end\" for itself") :-
    string_concat("end", _, Name).
problem(Name, _, _, Old, Variables, _, Message) :-
    Name \== Old,
    memberchk(variable(Name, _, _), Variables),
    format(string(Message), "There is already a variable \\~w", [Name]).
problem(Name, _, _, _, _, Preamble, Message) :-
    preamble_defines(Preamble, Name),
    format(string(Message), "The preamble file already defines \\~w", [Name]).
problem(Name, _, _, _, _, _, Message) :-
    latex_name(Name),
    format(string(Message), "\\~w is already a command of LaTeX", [Name]).
problem(_, _, Def, _, _, _, "Write what it stands for") :-
    split_string(Def, "", " \t\r\n", [""]).
problem(_, _, Def, _, _, _, "Write \\% for a percent sign: a % alone starts a comment") :-
    \+ mask_comments(Def, Def).
problem(_, _, Def, _, _, _, "The braces { } do not match, or it ends with a \\") :-
    string_codes(Def, Cs),
    \+ balanced(Cs, 0).
problem(_, N, Def, _, _, _, Message) :-
    string_codes(Def, Cs),
    wrong_argument(Cs, N),
    (   N =:= 0
    ->  Message = "It has no arguments: write \\# for the sign #"
    ;   format(string(Message), "Use # only for the arguments, from #1 to #~d, and \\# for the sign", [N])
    ).
problem(Name, N, Def, Old, Variables, _, "It would be defined by itself, directly or through another variable") :-
    exclude(called(Old), Variables, Others),
    All = [variable(Name, N, Def)|Others],
    findall(A-B, ( member(variable(A, _, D), All), variables_used(All, D, Us),
                   member(variable(B, _, _), Us) ), Edges),
    vertices_edges_to_ugraph([], Edges, Graph),
    transitive_closure(Graph, Closure),
    member(V-Vs, Closure),
    memberchk(V, Vs).

called(Name, variable(Name, _, _)).

letter(C) :- C < 128, code_type(C, alpha), C \== 0'_.

balanced([], 0).
balanced([0'\\,_|Cs], D) :- !, balanced(Cs, D).
balanced([0'\\], _) :- !, fail.
balanced([0'{|Cs], D0) :- !, D is D0+1, balanced(Cs, D).
balanced([0'}|Cs], D0) :- !, D0 > 0, D is D0-1, balanced(Cs, D).
balanced([_|Cs], D) :- balanced(Cs, D).

wrong_argument([0'\\,_|Cs], N) :- !, wrong_argument(Cs, N).
wrong_argument([0'#|Cs], N) :-
    !,
    (   Cs = [C|Rest], code_type(C, digit(I)), I >= 1, I =< N
    ->  wrong_argument(Rest, N)
    ;   true
    ).
wrong_argument([_|Cs], N) :- wrong_argument(Cs, N).

%   Defined there, as in \newcommand{\name}, \def\name or \let\name

preamble_defines(Preamble0, Name) :-
    mask_comments(Preamble0, Preamble),
    command_places(Preamble, Places),
    nextto(at(Defines, _, E), at(Name, S, _), Places),
    memberchk(Defines, ["newcommand", "renewcommand", "providecommand",
                        "DeclareRobustCommand", "DeclareMathOperator",
                        "NewDocumentCommand", "def", "gdef", "edef", "let",
                        "newlength", "newsavebox"]),
    L is S-1-E,                             % without the backslash
    sub_string(Preamble, E, L, _, Between),
    split_string(Between, "", "*{ \t\r\n", [""]),
    !.

latex_name(Name) :-
    latex_commands(Commands),
    member(command(Template, _), Commands),
    command_places(Template, [at(Name, 1, _)|_]),   % 1: after the backslash
    !.
latex_name(Name) :-
    memberchk(Name, ["a", "b", "c", "d", "i", "j", "k", "l", "o", "r", "t", "u", "v",
                     "H", "L", "O", "P", "S", "AA", "aa", "AE", "ae", "OE", "oe", "ss",
                     "par", "date", "today", "title", "author", "abstract", "and",
                     "def", "let", "the", "if", "else", "fi", "or", "input", "include",
                     "begin", "item", "label", "ref", "cite", "page", "section",
                     "newline", "TeX", "LaTeX", "max", "min", "log", "exp", "sin",
                     "cos", "tan", "det", "dim", "gcd", "inf", "sup", "lim", "Pr",
                     "in", "to", "mod", "bmod", "pi", "mu", "nu", "xi", "sum",
                     "time", "year", "month", "day", "box", "count", "number",
                     "small", "large", "tiny", "text", "space", "hline", "line",
                     "vector", "index", "font", "refused", "mark", "arg", "deg", "ker", "hom",
                     "span"]).


                /*******************************
                *           IN A TEXT          *
                *******************************/

%   command_places(+Text, -Places): at(Name, Start, End) for each command made of
%   letters, in order. Start is that of the name, after the backslash.

command_places(Text, Places) :-
    string_codes(Text, Cs),
    places(Cs, 0, Places).

places([], _, []).
places([0'\\,C|Cs], N0, Places) :-
    !,
    S is N0+1,
    (   letter(C)
    ->  name([C|Cs], Ls, Rest),
        length(Ls, L),
        string_codes(Name, Ls),
        E is S+L,
        Places = [at(Name, S, E)|Places1],
        places(Rest, E, Places1)
    ;   N is N0+2,
        places(Cs, N, Places)
    ).
places([_|Cs], N0, Places) :- N is N0+1, places(Cs, N, Places).

name([C|Cs], [C|Ls], Rest) :- letter(C), !, name(Cs, Ls, Rest).
name(Rest, [], Rest).

%!  variables_used(+Variables, +Text, -Used)
%   Those of Variables that are in Text, in the order of Variables

variables_used([], _, []) :- !.
variables_used(Variables, Text, Used) :-
    command_places(Text, Places),
    include(used_at(Places), Variables, Used).

used_at(Places, variable(Name, _, _)) :-
    memberchk(at(Name, _, _), Places).

%!  variables_behind(+Variables, +Text, -Used)
%   Also those in the definitions of the ones in Text, and so on

variables_behind(Variables, Text, Used) :-
    variables_used(Variables, Text, Used0),
    behind(Used0, Variables, Used0, Used).

behind([], _, Used0, Used) :- !, Used = Used0.
behind(New, Variables, Used0, Used) :-
    findall(V, ( member(variable(_, _, D), New), variables_used(Variables, D, Vs), member(V, Vs) ), More0),
    sort(More0, More1),
    subtract(More1, Used0, More),
    append(Used0, More, Used1),
    behind(More, Variables, Used1, Used).

%!  rename_in(+Old, +New, +Text0, -Text)

rename_in(Old, New, Text0, Text) :-
    command_places(Text0, Places),
    findall(S-E, member(at(Old, S, E), Places), Ps),
    splice(Ps, 0, Text0, New, Parts),
    atomics_to_string(Parts, Text).

splice([], From, T, _, [Rest]) :-
    sub_string(T, From, _, 0, Rest).
splice([S-E|Ps], From, T, New, [Before, New|More]) :-
    N is S-From,
    sub_string(T, From, N, _, Before),
    splice(Ps, E, T, New, More).

%!  value_in(+Name, +Value, +Text0, -Text)
%   The value in the place of \name{} or \name, for a variable without arguments.
%   A value that starts with a letter must not join a command before it, nor one
%   that ends with a command the letter after it.

value_in(Name, Value, Text0, Text) :-
    command_places(Text0, Places),
    (   select(at(Name, S, E0), Places, _)
    ->  Slash is S-1,
        sub_string(Text0, 0, Slash, _, Before),
        sub_string(Text0, E0, _, 0, After0),
        ( string_concat("{}", After, After0) -> true ; After = After0 ),
        (   memberchk(at(_, _, Slash), Places), first_letter(Value)
        ->  format(string(V), "{~w}", [Value])
        ;   command_places(Value, VPlaces), string_length(Value, L),
            memberchk(at(_, _, L), VPlaces), first_letter(After)
        ->  string_concat(Value, "{}", V)
        ;   V = Value
        ),
        value_in(Name, Value, After, Rest),
        atomics_to_string([Before, V, Rest], Text)
    ;   Text = Text0
    ).

first_letter(S) :-
    string_code(1, S, C),
    letter(C).

%!  lost_blank(+Variables, +Kind, +Text, -Name) is nondet.
%   Name is that of a variable whose next word will be joined to it: in \n of,
%   LaTeX drops the blank. In formulas, blanks do not count.

lost_blank(Variables, Kind, Text, Name) :-
    member(variable(Name, 0, Def), Variables),
    \+ string_concat(_, "\\xspace", Def),
    once(( mask_comments(Text, Code),
           command_places(Code, Places),
           member(at(Name, _, E), Places),
           sub_string(Code, E, _, 0, After),
           string_codes(After, Cs),
           blanks(Cs, 0, Lines, Next), Next \== Cs,
           Lines < 2,
           starts_word(Next),
           ( Kind == equation -> Start = maths ; Start = text ),
           syntax_parts(Text, Start, Parts),
           \+ ( member(part(formula, F, L), Parts), E >= F, E < F+L ) )).

blanks([0'\n|Cs], N0, N, Rest) :- !, N1 is N0+1, blanks(Cs, N1, N, Rest).
blanks([C|Cs], N0, N, Rest) :- memberchk(C, ` \t\r`), !, blanks(Cs, N0, N, Rest).
blanks(Rest, N, N, Rest).

starts_word([0'\\,C|_]) :- !, ( letter(C) -> true ; memberchk(C, `(%$`) ).
starts_word([C|_]) :- ( code_type(C, alnum) -> true ; memberchk(C, `($[{"\``) ).
