/*  LogicalCompose: title, authors, journal template, keywords and abstract.

    They are kept in the project as article(Title, Authors, Template, Keywords):
      Title     string, "" if not set
      Authors   list of author(Name, Affiliation, Email), all strings
      Template  name of a template in logicalcompose.ini, "" if not set
      Keywords  list of strings, in LaTeX

    The preamble file belongs to the user and is never changed. What is set
    here comes after it, and wins; what is not set is left to the preamble.
    Keywords are the exception: if the preamble writes them, they cannot be
    taken back, so those set here are left out.
*/
:- module(lc_article,
          [ no_article/1,           % -Article
            article_facts/2,        % ?Article, ?Facts
            authors_text/2,         % +Authors, -String
            text_authors/2,         % +String, -Authors
            keywords_text/2,        % +Keywords, -String
            text_keywords/2,        % +String, -Keywords
            sets_keywords/1,        % +PreambleText
            class_tex/2,            % +Article, -String
            title_tex/3,            % +Article, +PreambleText, -String
            front_tex/4,            % +Article, +PreambleText, +Abstract, -String
            template_style/3        % +Article, +PreambleText, -BibStyle
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_bib).
:- use_module(lc_config).

no_article(article("", [], "", [])).

%!  article_facts(+Article, -Facts)
%!  article_facts(-Article, +Facts)
%   As they are stored in the .lcp file

article_facts(article(Title, Authors, Template, Keywords), Facts) :-
    is_list(Facts),
    !,
    (   memberchk(title(Title0), Facts) -> Title = Title0 ; Title = "" ),
    (   memberchk(template(T0), Facts) -> Template = T0 ; Template = "" ),
    findall(author(N, A, E), member(author(N, A, E), Facts), Authors),
    findall(K, member(keyword(K), Facts), Keywords).
article_facts(article(Title, Authors, Template, Keywords), Facts) :-
    findall(F, (   Title \== "", F = title(Title)
               ;   member(F, Authors)
               ;   Template \== "", F = template(Template)
               ;   member(K, Keywords), F = keyword(K)
               ), Facts).

%   The name of an author, then the lines of the affiliation and the e-mail, as
%   they are to be printed; an empty line before the next author. If the first
%   line has a semicolon each line is an author: Name; affiliation; e-mail

authors_text(Authors, Text) :-
    maplist(author_lines, Authors, Blocks),
    atomic_list_concat(Blocks, '\n\n', Text0),
    atom_string(Text0, Text).

author_lines(author(N, A, E), Lines) :-
    exclude(==(""), [N, A, E], Parts),
    atomic_list_concat(Parts, '\n', Lines).

text_authors(Text, Authors) :-
    split_string(Text, "\n", "", Lines0),
    maplist(author_text_line, Lines0, Lines),
    blocks(Lines, Blocks),
    maplist(block_authors, Blocks, Lists),
    append(Lists, Authors).

%   The author may end a line as in LaTeX

author_text_line(Line0, Line) :-
    split_string(Line0, "", " \t\r", [Line1]),
    (   string_concat(Line2, "\\\\", Line1)
    ->  split_string(Line2, "", " \t", [Line])
    ;   Line = Line1
    ).

blocks(Lines, Blocks) :-
    (   append(Block, [""|Rest], Lines)
    ->  true
    ;   Block = Lines, Rest = []
    ),
    ( Block == [] -> Blocks = More ; Blocks = [Block|More] ),
    ( Rest == [] -> More = [] ; blocks(Rest, More) ).

block_authors([First|Lines], Authors) :-
    (   sub_string(First, _, _, _, ";")
    ->  maplist(line_author, [First|Lines], Authors)
    ;   parts_author([First|Lines], "\n", Author), Authors = [Author]
    ).

line_author(Line, Author) :-
    split_string(Line, ";", " \t", [Name|Fields0]),
    exclude(==(""), Fields0, Fields),
    parts_author([Name|Fields], "; ", Author).

parts_author([Name|Fields], Sep, author(Name, Affiliation, Email)) :-
    (   append(Before, [Last], Fields), email_address(Last)
    ->  Email = Last
    ;   Email = "", Before = Fields
    ),
    atomic_list_concat(Before, Sep, A),
    atom_string(A, Affiliation).

%   "E-mail: a@b.c" is a line to be printed as it is

email_address(S) :-
    sub_string(S, _, _, _, "@"),
    \+ ( member(Blank, [" ", "\t"]), sub_string(S, _, _, _, Blank) ).

%   Keywords are separated by semicolons or, if there are none, by commas

keywords_text(Keywords, Text) :-
    atomic_list_concat(Keywords, '; ', Text0),
    atom_string(Text0, Text).

text_keywords(Text, Keywords) :-
    ( sub_string(Text, _, _, _, ";") -> Sep = ";" ; Sep = "," ),
    split_string(Text, Sep, " \t\r\n", Parts),
    exclude(==(""), Parts, Keywords0),
    list_to_set(Keywords0, Keywords).


                /*******************************
                *            LATEX             *
                *******************************/

%!  class_tex(+Article, -S)
%   The \documentclass of the template. The one in the preamble file, which
%   is read afterwards, must then have no effect.

class_tex(article(_, _, Template, _), S) :-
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

class_name(article(_, _, Template, _), Preamble, Class) :-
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

title_and_authors(Class, article(Title, Authors, _, _), Preamble, S) :-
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
    class_name(Article, Preamble, Class),
    keywords_tex(Class, Article, Preamble, Inside, After),
    (   Abstract0 == ""
    ->  atomics_to_string([Inside, After], Abstract)
    ;   format(string(Abstract), "\\begin{abstract}~n~w~w\\end{abstract}~n~n~w",
               [Abstract0, Inside, After])
    ),
    (   Class == "elsarticle"
    ->  title_and_authors(Class, Article, Preamble, Titles),
        format(string(S), "\\begin{frontmatter}~n~w~w\\end{frontmatter}~n~n",
               [Titles, Abstract])
    ;   format(string(S), "\\maketitle~n~n~w", [Abstract])
    ).

%   Inside is for the end of the abstract, After for what follows it: each class
%   has its own place. The word before the keywords comes from the class or, in
%   a class that has none, from \keywordsname, which a preamble can define.

keywords_tex(Class, article(_, _, _, Keywords), Preamble, Inside, After) :-
    (   ( Keywords == [] ; sets_keywords(Preamble) )
    ->  Inside = "", After = ""
    ;   class_keywords(Class, Keywords, Preamble, Inside, After)
    ).

class_keywords("elsarticle", Ks, _, "", S) :-
    !,
    atomic_list_concat(Ks, ' \\sep ', All),
    format(string(S), "\\begin{keyword}~n~w~n\\end{keyword}~n~n", [All]).
class_keywords(Class, Ks, _, "", S) :-
    sub_string(Class, 0, _, _, "IEEEtran"),
    !,
    atomic_list_concat(Ks, ', ', All),
    format(string(S), "\\begin{IEEEkeywords}~n~w~n\\end{IEEEkeywords}~n~n", [All]).
class_keywords("llncs", Ks, _, S, "") :-
    !,
    atomic_list_concat(Ks, ' \\and ', All),
    format(string(S), "\\keywords{~w}~n", [All]).
class_keywords(_, Ks, Preamble, S, "") :-
    atomic_list_concat(Ks, ', ', All),
    ( babel_language(Preamble, L), keywords_name(L, Name) -> true ; Name = "Keywords" ),
    format(string(S),
           "\\providecommand\\keywordsname{~w}%~n\\par\\medskip\\noindent\\textbf{\\keywordsname:} ~w\\par~n",
           [Name, All]).

sets_keywords(Preamble) :-
    (   sets(Preamble, "keywords")
    ;   command_arguments(Preamble, ==("begin"), As),
        member(_-Env, As),
        memberchk(Env, ["keyword", "keywords", "IEEEkeywords"])
    ),
    !.

%   The last language given to babel is the main one

babel_language(Preamble, Language) :-
    sub_string(Preamble, End, _, _, "]{babel}"),
    sub_string(Preamble, 0, End, _, Before),
    split_string(Before, "[", "", Parts), last(Parts, Options),
    split_string(Options, ",", " \n\r\t%", Languages), last(Languages, Language),
    !.

keywords_name("italian",    "Parole chiave").
keywords_name("french",     "Mots-cl\\'es").
keywords_name("german",     "Schl\\\"usselw\\\"orter").
keywords_name("ngerman",    "Schl\\\"usselw\\\"orter").
keywords_name("spanish",    "Palabras clave").
keywords_name("portuguese", "Palavras-chave").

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
    exclude(only_a_name, Authors, Others),
    affiliations(Others, Affs),
    (   Affs = [_], Others == Authors -> Marks = false ; Marks = true ),
    maplist(springer_author(Affs, Marks), Authors, As),
    atomic_list_concat(As, ' \\and ', All),
    maplist(springer_institute(Authors), Affs, Is),
    atomic_list_concat(Is, '\n\\and ', Institutes),
    format(string(S), "\\author{~w}~n\\institute{~w}~n", [All, Institutes]).
authors_tex("elsarticle", Authors, S) :-
    !,
    affiliations(Authors, Affs),
    maplist(elsevier_author(Affs), Authors, As),
    findall(L, ( nth1(I, Affs, A0), A0 \== "", affiliation(A0, ', ', A),
                 format(string(L), "\\address[~d]{~w}~n", [I, A]) ), Ls),
    append(As, Ls, Lines),
    atomics_to_string(Lines, S).
authors_tex(_, Authors, S) :-
    maplist(stacked_author, Authors, As),
    atomic_list_concat(As, ' \\and ', All),
    format(string(S), "\\author{~w}~n", [All]).

affiliations(Authors, Affs) :-
    findall(A, member(author(_, A, _), Authors), As),
    list_to_set(As, Affs).

%   The lines of an affiliation, with Break between them

affiliation(A, Break, S) :-
    split_string(A, "\n", " ", Lines),
    atomic_list_concat(Lines, Break, S0),
    atom_string(S0, S).

%   Everything under the name, a line below the other

stacked_author(author(N, A0, E), S) :-
    affiliation(A0, '\\\\ ', A),
    ( E == "" -> M = "" ; email(E, M0), format(string(M), "\\texttt{~w}", [M0]) ),
    exclude(==(""), [N, A, M], Parts),
    atomic_list_concat(Parts, '\\\\ ', S).

plain_author(author(N, A0, E), S) :-
    affiliation(A0, ', ', A),
    email(E, M),
    (   A == "", E == "" -> S = N
    ;   A == "" -> format(string(S), "~w\\thanks{\\texttt{~w}}", [N, M])
    ;   E == "" -> format(string(S), "~w\\thanks{~w}", [N, A])
    ;   format(string(S), "~w\\thanks{~w. \\texttt{~w}}", [N, A, M])
    ).

ieee_author(author(N, A0, E), S) :-
    affiliation(A0, '\\\\ ', A),
    email(E, M),
    (   ( A == "" ; E == "" ) -> Sep = "" ; Sep = "\\\\ " ),
    format(string(S), "\\IEEEauthorblockN{~w}\\IEEEauthorblockA{~w~w~w}", [N, A, Sep, M]).

only_a_name(author(_, "", "")).

%   The authors without an affiliation share an entry with their addresses.
%   With a single affiliation there are numbers only if it is not for all.

springer_author(Affs, Marks, author(N, A, E), S) :-
    (   ( Marks == false ; only_a_name(author(N, A, E)) ) -> S = N
    ;   nth1(I, Affs, A), !, format(string(S), "~w\\inst{~d}", [N, I])
    ).

springer_institute(Authors, Aff0, S) :-
    affiliation(Aff0, '\\\\ ', Aff),
    findall(M, ( member(author(_, Aff0, E), Authors), E \== "", email(E, M) ), Ms),
    (   Ms == []
    ->  S = Aff
    ;   atomic_list_concat(Ms, ', ', All),
        ( Aff == "" -> Break = "" ; Break = "\\\\ " ),
        format(string(S), "~w~w\\email{~w}", [Aff, Break, All])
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
