/*  LogicalCompose: all the errors and warnings, each with its idea.

    Three sources:

      - the document itself, checked at every change: references, labels,
        citations;
      - the last PDF: everything in the log of LaTeX and in that of BibTeX;
      - the last View: the ideas that could not be rendered.

    What LaTeX said about an idea is dropped as soon as the idea changes,
    since it may no longer be true. It does not depend on XPCE; the event is

      lc(problems)         the list has changed
*/
:- module(lc_problems,
          [ problems/1,             % -Problems
            ref_problems/1,         % -Problems of the references, see doc_refs/3
            problems_compiled/2,    % +Doc, +Problems
            problems_viewed/2,      % +Doc, +Problems
            log_problems/4          % +TexFile, +Log, +BibLog, -Problems
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(broadcast)).
:- use_module(lc_model).
:- use_module(lc_session).
:- use_module(lc_refs).
:- use_module(lc_bib).
:- use_module(lc_config).
:- use_module(lc_latex).
:- use_module(lc_variables).
:- use_module(lc_links).

:- dynamic
    found/3,                        % pdf or view, Doc, Problems
    found_for/1,                    % session_number/1 of the above
    current/1.                      % last list sent to the listeners

%!  problems(-Problems)
%
%   List of problem(Severity, Id, Message): errors first, then warnings, both
%   in text order. Id is 0 if the problem is not in an idea.

problems(Problems) :-
    session_doc(Doc),
    findall(P, live(Doc, P), Live),
    findall(P, in_run(pdf, Doc, P), Pdf0),
    exclude(known(Live), Pdf0, Pdf),
    findall(P, ( in_run(view, Doc, P), P = problem(error, Id, _),
                 \+ memberchk(problem(error, Id, _), Pdf) ), View),
    append([Live, Pdf, View], All0),
    list_to_set(All0, All),
    doc_order(Doc, Ids),
    findall(k(S, N)-P,
            ( member(P, All), P = problem(Severity, Id, _),
              nth1(S, [error, warning], Severity),
              ( nth1(N, Ids, Id) -> true ; N = 0 ) ),
            Pairs0),
    keysort(Pairs0, Pairs),
    findall(P, member(_-P, Pairs), Problems).

in_run(Run, Doc, P) :-
    found(Run, Doc0, Ps),
    member(P, Ps),
    P = problem(_, Id, _),
    (   Id =:= 0
    ->  true
    ;   contents(Doc0, Id, Same),
        contents(Doc, Id, Same)
    ).

contents(Doc, Id, c(Kind, Title, Text)) :-
    doc_node(Doc, Id, node(_, Kind, Title, Text0, _, _)),
    without_links(Text0, Text).             % their numbers may change

%   LaTeX repeats what is already known, with fewer details

known(_, problem(warning, _, Msg)) :-
    sub_string(Msg, _, _, _, "There were "), !.
known(Live, problem(warning, _, Msg)) :-
    member(What-Known, [ "Reference `"-"Refers to ~w, but ",
                         "Citation `"-"~w is ",
                         "Label `"-"The label ~w is " ]),
    sub_string(Msg, _, _, After, What),
    !,
    sub_string(Msg, _, After, 0, Rest),
    split_string(Rest, "'", "", [Name|_]),
    format(string(Start), Known, [Name]),
    member(problem(_, _, M), Live),
    string_concat(Start, _, M),
    !.


                /*******************************
                *         THE DOCUMENT         *
                *******************************/

live(_, problem(warning, Id, Msg)) :-
    ref_problems(Problems),
    member(P, Problems),
    ref_problem(P, Id, Msg).
live(Doc, problem(warning, Id, Msg)) :-
    (   session_bib(Bib)
    ->  catch(bib_refs(Bib, Refs, _), _, fail),
        Where = "is not in the .bib file"
    ;   Refs = [], Where = "is cited, but there is no .bib file"
    ),
    unknown_citations(Doc, Refs, Pairs),
    member(Id-Key, Pairs),
    format(string(Msg), "~w ~w", [Key, Where]).
live(_, problem(warning, Id, Msg)) :-
    session_bib(Bib),
    catch(bib_refs(Bib, Refs, _), _, fail),
    session_article_doc(Article),
    unexplained_table_citations(Article, Refs, Pairs),
    member(Id-Key, Pairs),
    format(string(Msg), "~w is cited in this table, but no text of the article discusses it", [Key]).
live(Doc, problem(warning, A, Msg)) :-      % the author's reason, or none, clears it
    arrow_why(Doc, A-B, _, why(Text, doubt)),
    doc_node(Doc, B, node(_, _, Title, _, _, _)),
    format(string(Msg), "Arrow to \"~w\". AI: ~w", [Title, Text]).
live(_, problem(warning, Id, Msg)) :-      % a computed variable out of date
    session_stale(Names),
    member(Name, Names),
    session_variable_uses(Name, Uses),
    ( member(Id, Uses), integer(Id) -> true ; Id = 0 ),
    (   session_code_error(Name, Error)
    ->  split_string(Error, "\n", " \t\r", Lines),
        exclude(==(""), Lines, [First|_]),
        format(string(Msg), "\\~w not calculated: ~w", [Name, First])
    ;   format(string(Msg), "\\~w: its value is out of date (Edit > Recalculate, Shift+F10)", [Name])
    ).
live(_, problem(warning, Id, Msg)) :-
    session_link_problems(Problems),
    member(Id-Msg, Problems).
live(Doc, problem(warning, Id, Msg)) :-
    session_variables(Variables),
    Variables \== [],
    Doc = doc(Nodes, _, _),
    member(node(Id, Kind, Title, Text, _, _), Nodes),
    (   lost_blank(Variables, Kind, Text, Name)
    ;   Kind \== text, lost_blank(Variables, text, Title, Name)    % that of a text is a comment
    ),
    format(string(Msg), "LaTeX drops the blank after \\~w: write \\~w{}", [Name, Name]).
live(Doc, problem(warning, Id, "Another abstract: they are printed together. For the parts of one, use sub-sections below it")) :-
    doc_order(Doc, Ids),
    findall(I, ( member(I, Ids), doc_node(Doc, I, node(_, abstract, _, _, _, _)) ), [_|More]),
    member(Id, More).

%!  ref_problems(-Problems)
%   Those of the document as the user sees it. A new version of a passage has
%   the labels of the old one: they are repeated only once it is accepted.

ref_problems(Problems) :-
    session_doc(Doc),
    session_article_doc(Article),
    doc_refs(Doc, _, Problems0),
    doc_refs(Article, _, InArticle),
    exclude(only_with_proposals(InArticle), Problems0, Problems).

only_with_proposals(InArticle, duplicate(Id, L)) :-
    \+ memberchk(duplicate(Id, L), InArticle).

ref_problem(undefined(Id, L), Id, Msg) :-
    format(string(Msg), "Refers to ~w, but nothing has that label", [L]).
ref_problem(duplicate(Id, L), Id, Msg) :-
    format(string(Msg), "The label ~w is defined more than once", [L]).
ref_problem(early(Id, L), Id, Msg) :-
    format(string(Msg), "~w comes before the caption: its number is wrong", [L]).


                /*******************************
                *             RUNS             *
                *******************************/

%!  problems_compiled(+Doc, +Problems)
%!  problems_viewed(+Doc, +Problems)
%   The results of a run of LaTeX on Doc replace those of the one before

problems_compiled(Doc, Ps) :- run(pdf, Doc, Ps).
problems_viewed(Doc, Ps)   :- run(view, Doc, Ps).

run(Run, Doc, Ps) :-
    forget_other_project,
    retractall(found(Run, _, _)),
    assertz(found(Run, Doc, Ps)),
    refresh.

forget_other_project :-
    session_number(N),
    (   found_for(N)
    ->  true
    ;   retractall(found(_, _, _)),
        retractall(found_for(_)),
        assertz(found_for(N))
    ).

refresh :-
    problems(New),
    (   current(New)
    ->  true
    ;   retractall(current(_)),
        assertz(current(New)),
        broadcast(lc(problems))
    ).

event(document(_)).
event(text(_, _)).
event(bibliography).
event(marks).

:- listen(lc_problems, lc(Event), ( lc_problems:event(Event) -> lc_problems:refresh ; true )).
:- listen(lc_problems, lc(file), ( lc_problems:forget_other_project, lc_problems:refresh )).


                /*******************************
                *             LOGS             *
                *******************************/

%!  log_problems(+TexFile, +Log, +BibLog, -Problems)
%   Problems in the log of LaTeX and in that of BibTeX; "" if it was not run. TexFile was made by export_tex.

log_problems(Tex, Log, BibLog, Problems) :-
    split_string(Log, "\n", "\r", Lines0),
    file_base_name(Tex, Name),
    join_broken(Lines0, Name, Lines),
    tex_nodes(Tex, Nodes),
    phrase(log(Lines, preamble), Found),
    findall(P,
            ( member(F, Found), located(F, Name, Nodes, P)
            ; bib_problem(BibLog, P) ),
            Ps0),
    (   member(problem(error, _, M), Ps0), \+ fatal(M)
    ->  exclude(is_fatal, Ps0, Ps1)         % only the end of the others
    ;   Ps1 = Ps0
    ),
    (   memberchk(problem(error, _, _), Ps1)
    ->  exclude(first_run, Ps1, Ps)
    ;   Ps = Ps1
    ),
    list_to_set(Ps, Problems).

%   After an error latexmk does not run LaTeX again, and in the first run every
%   reference and citation is undefined.

first_run(problem(warning, _, M)) :-
    ( Start = "Reference `" ; Start = "Citation `" ),
    sub_string(M, _, _, _, Start),
    sub_string(M, _, _, 0, "undefined"),
    !.

%   LaTeX breaks its lines after 79 characters. MiKTeX (24.1) does so even if
%   max_print_line, set by run_program, asks for longer ones.

%   A line may also have that length by itself: a message never goes on in it.

join_broken([L1,L2|Ls], Name, Joined) :-
    string_length(L1, Len),
    Len > 0, Len mod 79 =:= 0,
    L2 \== "",
    \+ new_message(L1, L2, Name),
    !,
    string_concat(L1, L2, L),
    join_broken([L|Ls], Name, Joined).
join_broken([L|Ls], Name, [L|Js]) :- join_broken(Ls, Name, Js).
join_broken([], _, []).

new_message(_, L, _) :-
    member(Start, ["! ", "LaTeX Warning: ", "Overfull \\", "Underfull \\"]),
    string_concat(Start, _, L),
    !.
new_message(L1, L, Name) :-                 % not the second half of a path
    error_line(L, File, _, _),
    (   atom_string(Name, File)
    ->  \+ ( sub_string(L1, _, 1, 0, Last), memberchk(Last, ["/", "\\"]) )
    ;   sub_atom(File, 0, _, _, './')
    ;   is_absolute_file_name(File)
    ),
    !.

is_fatal(problem(error, _, M)) :- fatal(M).

fatal(M) :- sub_string(M, _, _, _, "Emergency stop"), !.
fatal(M) :- sub_string(M, _, _, _, "Fatal error"), !.

%   log(+Lines, +Part)// describes found(Severity, File, Line, Part, Message).
%   File is main if the log does not name it. Part is where LaTeX was, since
%   the line numbers alone do not say in which file they are: preamble, body,
%   or references, which are a file made by BibTeX.

log([], _) --> [].
log([L|Ls], Part0) -->
    { part(L, Part0, Part) },
    log_line(L, Ls, Part),
    log(Ls, Part).

part(L, _, body)       :- string_concat("\\openout1", _, L), !.
part(L, _, references) :- sub_string(L, _, _, _, ".bbl"), sub_string(L, _, _, _, "("), !.
part(_, Part, Part).

log_line(L, Ls, Part) -->
    { error_line(L, File, N, Msg0), !, detail(Msg0, Ls, Msg) },
    [ found(error, File, N, Part, Msg) ].
log_line(L, _, Part) -->
    { string_concat("! ", Msg, L), ! },
    [ found(error, main, 0, Part, Msg) ].
log_line(L, Ls, Part) -->
    { sub_string(L, B, _, A, "Warning: "),
      sub_string(L, 0, B, _, Who0),
      warning_source(Who0, Who),
      !,
      sub_string(L, _, A, 0, Msg0),
      continued(Who, Ls, More),
      atomic_list_concat([Msg0|More], ' ', Msg1),
      (   on_line(Msg1, N, Msg2) -> true ; N = 0, atom_string(Msg1, Msg2) ),
      ( Who == "" -> Msg = Msg2 ; format(string(Msg), "~w: ~w", [Who, Msg2]) ),
      (   passing(Msg2) -> Found = [] ; Found = [found(warning, main, N, Part, Msg)] ) },
    Found.
log_line(L, _, Part) -->
    { string_concat("Overfull \\", Rest, L),
      split_string(Rest, " ", "(", [Box, Pt, _, Way0|_]),   % \hbox (3.2pt too wide)
      string_concat(Number, "pt", Pt),
      number_string(Points, Number),
      config(problems, overfull, Limit),
      Points >= Limit,
      !,
      split_string(Way0, "", ")", [Way]),
      (   first_line(Rest, N) -> true ; N = 0 ),
      (   Box == "hbox"
      ->  format(string(Msg), "~1fpt too ~w for the line", [Points, Way])
      ;   format(string(Msg), "~1fpt too ~w for the page", [Points, Way])
      ) },
    [ found(warning, main, N, Part, Msg) ].
log_line(_, _, _) --> [].

warning_source("LaTeX ", "") :- !.
warning_source("LaTeX Font ", "Font") :- !.
warning_source("pdfTeX ", "pdfTeX") :- !.
warning_source(Who0, Who) :-
    member(Start, ["Package ", "Class "]),
    string_concat(Start, Name, Who0),
    !,
    split_string(Name, "", " ", [Who]).

%   The lines after the first one start with the name in brackets

continued(Who, [L|Ls], [Text|More]) :-
    ( Who == "Font" -> Start = "(Font)" ; format(string(Start), "(~w)", [Who]) ),
    string_concat(Start, Rest, L),
    !,
    normalize_space(string(Text), Rest),
    continued(Who, Ls, More).
continued(_, _, []).

%   "Text on input line 12."

on_line(Msg0, N, Msg) :-
    sub_string(Msg0, B, _, A, " on input line "),
    sub_string(Msg0, _, A, 0, Rest),
    split_string(Rest, "", ". ", [NS]),
    number_string(N, NS),
    sub_string(Msg0, 0, B, _, Msg).

%   Told by LaTeX to itself, or to latexmk

passing(Msg) :- sub_string(Msg, _, _, _, "Rerun"), !.
passing(Msg) :- sub_string(Msg, _, _, _, "rerun"), !.

first_line(Rest, N) :-
    ( Before = " at lines " ; Before = " at line " ),
    sub_string(Rest, _, _, A, Before),
    !,
    sub_string(Rest, _, A, 0, Numbers),
    split_string(Numbers, "-", " ", [NS|_]),
    number_string(N, NS).

%   LaTeX stops reading a line where it finds the error, and shows it a few
%   lines below as "l.12 text": its last word is what LaTeX did not like.

detail(Msg0, Ls, Msg) :-
    length(Near0, 8),
    ( append(Near0, _, Ls) -> Near = Near0 ; Near = Ls ),
    member(L, Near),
    string_concat("l.", Rest, L),
    sub_string(Rest, B, _, _, " "),
    !,
    sub_string(Rest, B, _, 0, Text0),
    normalize_space(string(Text), Text0),
    (   Text == ""
    ->  Msg = Msg0
    ;   string_length(Text, Len),
        (   Len > 40
        ->  sub_string(Text, _, 40, 0, End), string_concat("...", End, Shown)
        ;   Shown = Text
        ),
        format(string(Msg), "~w  After: ~w", [Msg0, Shown])
    ).
detail(Msg, _, Msg).

%   An environment without its end: LaTeX finds out later, but says where it
%   began.

located(found(error, _, _, body, Msg0), _, Nodes, problem(error, Id, Msg)) :-
    sub_string(Msg0, B, _, A, " on input line "),
    sub_string(Msg0, _, A, 0, Rest),
    sub_string(Rest, D, _, _, " ended by "),
    !,
    sub_string(Rest, 0, D, After, NS),
    number_string(N, NS),
    node_at(Nodes, N, Id),
    sub_string(Rest, _, After, 0, End0),
    (   sub_string(End0, E, _, _, "  After: ") -> sub_string(End0, 0, E, _, End) ; End = End0 ),
    sub_string(Msg0, 0, B, _, Begin),
    string_concat(Begin, End, Msg).
located(found(Severity, File, N, Part, Msg0), Name, Nodes, problem(Severity, Id, Msg)) :-
    (   ( File == main, Part == body ; File \== main, file_base_name(File, Name) ),
        N > 0
    ->  node_at(Nodes, N, Id), Msg = Msg0
    ;   File \== main, \+ file_base_name(File, Name)
    ->  Id = 0, file_base_name(File, Base),
        format(string(Msg), "~w, line ~d: ~w", [Base, N, Msg0])
    ;   Part == references
    ->  Id = 0, string_concat("In the references: ", Msg0, Msg)
    ;   Id = 0, Msg = Msg0
    ).

%   Nodes is a list of Line-Id, the last one first

node_at(Nodes, N, Id) :-
    (   member(Line-Id0, Nodes), Line =< N -> Id = Id0 ; Id = 0 ).

%   Warning--empty journal in kahn1962

bib_problem(BibLog, problem(warning, Id, Msg)) :-
    split_string(BibLog, "\n", "\r", Lines),
    member(L, Lines),
    string_concat("Warning--", W, L),
    \+ sub_string(W, _, _, _, "database entry for"),    % an unknown citation
    split_string(W, " ", "", Words),
    last(Words, Key),
    (   key_node(Key, Id) -> true ; Id = 0 ),
    string_concat("In the .bib file: ", W, Msg).
bib_problem(BibLog, problem(error, 0, Msg)) :-
    bibtex_error(BibLog, N, What),
    format(string(Msg), "In the .bib file, line ~w: ~w", [N, What]).

%   The first idea that cites Key

key_node(Key, Id) :-
    session_doc(Doc),
    doc_order(Doc, Ids),
    member(Id, Ids),
    doc_node(Doc, Id, node(_, _, _, Text, _, _)),
    cited_keys(Text, Keys),
    memberchk(Key, Keys),
    !.
