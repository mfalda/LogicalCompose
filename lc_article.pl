/*  LogicalCompose: title, authors, journal template and abstract.

    They are kept in the project as article(Title, Authors, Template):
      Title     string, "" if not set
      Authors   list of author(Name, Affiliation, Email), all strings
      Template  name of a template in logicalcompose.ini, "" if not set

    The preamble file belongs to the user and is never changed. What is set
    here comes after it, and wins; what is not set is left to the preamble.
*/
:- module(lc_article,
          [ no_article/1,           % -Article
            article_facts/2,        % ?Article, ?Facts
            authors_text/2,         % +Authors, -String
            text_authors/2,         % +String, -Authors
            class_tex/2,            % +Article, -String
            title_tex/3,            % +Article, +PreambleText, -String
            front_tex/4,            % +Article, +PreambleText, +Abstract, -String
            template_style/3        % +Article, +PreambleText, -BibStyle
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_bib).
:- use_module(lc_config).

no_article(article("", [], "")).

%!  article_facts(+Article, -Facts)
%!  article_facts(-Article, +Facts)
%   As they are stored in the .lcp file

article_facts(article(Title, Authors, Template), Facts) :-
    is_list(Facts),
    !,
    (   memberchk(title(Title0), Facts) -> Title = Title0 ; Title = "" ),
    (   memberchk(template(T0), Facts) -> Template = T0 ; Template = "" ),
    findall(author(N, A, E), member(author(N, A, E), Facts), Authors).
article_facts(article(Title, Authors, Template), Facts) :-
    findall(F, (   Title \== "", F = title(Title)
               ;   member(F, Authors)
               ;   Template \== "", F = template(Template)
               ), Facts).

%   One author for each line: Name; affiliation; e-mail

authors_text(Authors, Text) :-
    maplist(author_line, Authors, Lines),
    atomic_list_concat(Lines, '\n', Text0),
    atom_string(Text0, Text).

author_line(author(N, A, E), Line) :-
    (   E \== "" -> Parts = [N, A, E]
    ;   A \== "" -> Parts = [N, A]
    ;   Parts = [N]
    ),
    atomic_list_concat(Parts, '; ', Line).

text_authors(Text, Authors) :-
    split_string(Text, "\n", " \t\r", Lines),
    findall(A, ( member(L, Lines), L \== "", line_author(L, A) ), Authors).

%   The last field is the e-mail only if it has an "@"

line_author(Line, author(Name, Affiliation, Email)) :-
    split_string(Line, ";", " \t", [Name|Fields0]),
    exclude(==(""), Fields0, Fields),
    (   append(Before, [Last], Fields), sub_string(Last, _, _, _, "@")
    ->  Email = Last
    ;   Email = "", Before = Fields
    ),
    atomic_list_concat(Before, '; ', A),
    atom_string(A, Affiliation).


                /*******************************
                *            LATEX             *
                *******************************/

%!  class_tex(+Article, -S)
%   The \documentclass of the template. The one in the preamble file, which
%   is read afterwards, must then have no effect.

class_tex(article(_, _, Template), S) :-
    (   template_class(Template, Line)
    ->  format(string(S),
               "~w~n% The class set in the preamble file is ignored:~n\c
                \\makeatletter\\def\\documentclass#1#{\\@gobble}\\makeatother~n",
               [Line])
    ;   S = ""
    ).

template_class(Template, Line) :-
    Template \== "",
    templates(Pairs),
    memberchk(Template-Line, Pairs).

class_name(article(_, _, Template), Preamble, Class) :-
    (   template_class(Template, Line) -> true ; Line = Preamble ),
    command_arguments(Line, ==("documentclass"), [_-Class0|_]),
    !,
    (   Class0 == "IEEEtran", sub_string(Line, _, _, _, "conference")
    ->  Class = "IEEEtran, conference"      % other commands for the authors
    ;   Class = Class0
    ).
class_name(_, _, "article").

template_style(Article, Preamble, Style) :-
    class_name(Article, Preamble, Class),
    class_style(Class, Style).

class_style("IEEEtran",   'IEEEtran').
class_style("IEEEtran, conference", 'IEEEtran').
class_style("elsarticle", 'elsarticle-num').
class_style("llncs",      splncs04).

%!  title_tex(+Article, +PreambleText, -S)
%   \title and \author, to be written after the preamble; "" for elsarticle,
%   where front_tex/4 writes them

title_tex(Article, Preamble, S) :-
    class_name(Article, Preamble, Class),
    (   Class == "elsarticle"
    ->  S = ""
    ;   title_and_authors(Class, Article, Preamble, S)
    ).

title_and_authors(Class, article(Title, Authors, _), Preamble, S) :-
    (   Title \== ""
    ->  one_line(Title, T), format(string(S1), "\\title{~w}~n", [T])
    ;   sets(Preamble, "title")
    ->  S1 = ""
    ;   S1 = "\\title{Untitled}\n"
    ),
    (   Authors \== []
    ->  authors_tex(Class, Authors, S2)
    ;   ( sets(Preamble, "author") ; Class == "elsarticle" )
    ->  S2 = ""
    ;   S2 = "\\author{}\n"
    ),
    string_concat(S1, S2, S).

sets(Preamble, Command) :-
    command_arguments(Preamble, ==(Command), [_|_]).

one_line(S0, S) :-
    split_string(S0, "\n\r", " ", Ls),
    atomic_list_concat(Ls, ' ', S).

%!  front_tex(+Article, +PreambleText, +Abstract, -S)
%   What follows \begin{document}. Abstract is "" if there is none.

front_tex(Article, Preamble, Abstract0, S) :-
    (   Abstract0 == ""
    ->  Abstract = ""
    ;   format(string(Abstract), "\\begin{abstract}~n~w\\end{abstract}~n~n", [Abstract0])
    ),
    class_name(Article, Preamble, Class),
    (   Class == "elsarticle"
    ->  title_and_authors(Class, Article, Preamble, Titles),
        format(string(S), "\\begin{frontmatter}~n~w~w\\end{frontmatter}~n~n",
               [Titles, Abstract])
    ;   format(string(S), "\\maketitle~n~n~w", [Abstract])
    ).

authors_tex("IEEEtran", Authors, S) :-
    !,
    maplist(plain_author, Authors, As),
    atomic_list_concat(As, ', ', All),
    format(string(S), "\\author{~w}~n", [All]).
authors_tex("IEEEtran, conference", Authors, S) :-
    !,
    maplist(ieee_author, Authors, As),
    atomic_list_concat(As, '\n\\and ', All),
    format(string(S), "\\author{~w}~n", [All]).
authors_tex("llncs", Authors, S) :-
    !,
    affiliations(Authors, Affs),
    maplist(springer_author(Affs), Authors, As),
    atomic_list_concat(As, ' \\and ', All),
    maplist(springer_institute(Authors), Affs, Is),
    atomic_list_concat(Is, '\n\\and ', Institutes),
    format(string(S), "\\author{~w}~n\\institute{~w}~n", [All, Institutes]).
authors_tex("elsarticle", Authors, S) :-
    !,
    affiliations(Authors, Affs),
    maplist(elsevier_author(Affs), Authors, As),
    findall(L, ( nth1(I, Affs, A), A \== "",
                 format(string(L), "\\address[~d]{~w}~n", [I, A]) ), Ls),
    append(As, Ls, Lines),
    atomics_to_string(Lines, S).
authors_tex(_, Authors, S) :-
    maplist(plain_author, Authors, As),
    atomic_list_concat(As, ' \\and ', All),
    format(string(S), "\\author{~w}~n", [All]).

affiliations(Authors, Affs) :-
    findall(A, member(author(_, A, _), Authors), As),
    list_to_set(As, Affs).

plain_author(author(N, A, E), S) :-
    email(E, M),
    (   A == "", E == "" -> S = N
    ;   A == "" -> format(string(S), "~w\\thanks{\\texttt{~w}}", [N, M])
    ;   E == "" -> format(string(S), "~w\\thanks{~w}", [N, A])
    ;   format(string(S), "~w\\thanks{~w. \\texttt{~w}}", [N, A, M])
    ).

ieee_author(author(N, A, E), S) :-
    email(E, M),
    (   ( A == "" ; E == "" ) -> Sep = "" ; Sep = "\\\\ " ),
    format(string(S), "\\IEEEauthorblockN{~w}\\IEEEauthorblockA{~w~w~w}", [N, A, Sep, M]).

springer_author(Affs, author(N, A, _), S) :-
    (   Affs = [_] -> S = N
    ;   nth1(I, Affs, A), !, format(string(S), "~w\\inst{~d}", [N, I])
    ).

springer_institute(Authors, Aff, S) :-
    findall(M, ( member(author(_, Aff, E), Authors), E \== "", email(E, M) ), Ms),
    (   Ms == []
    ->  S = Aff
    ;   atomic_list_concat(Ms, ', ', All),
        format(string(S), "~w\\\\ \\email{~w}", [Aff, All])
    ).

elsevier_author(Affs, author(N, A, E), S) :-
    (   A == "" -> Mark = ""
    ;   nth1(I, Affs, A), !, format(string(Mark), "[~d]", [I])
    ),
    (   E == "" -> Mail = "" ; format(string(Mail), "\\ead{~w}~n", [E]) ),
    format(string(S), "\\author~w{~w}~n~w", [Mark, N, Mail]).

%   The title, the names and the affiliations are LaTeX; an address is not

email(E, M) :-
    atomic_list_concat(Parts, '_', E),
    atomic_list_concat(Parts, '\\_', M).
