/*  LogicalCompose: references from a .bib file.

    BibTeX itself reads the file, through a small style that lists the entries
    instead of formatting them. This way @string, crossref, nested braces and
    names are understood exactly as they will be when the PDF is made.
*/
:- module(lc_bib,
          [ bib_refs/3,             % +BibFile, -Refs, -Problem
            bib_abstracts/2,        % +BibFile, -Pairs
            ref_label/2,            % +Ref, -String
            ref_matches/2,          % +Words, +Ref
            search_words/2,         % +Text, -Words
            cited_keys/2,           % +LaTeX, -Keys
            command_arguments/3,    % +LaTeX, :Test, -Pairs
            unknown_citations/3,    % +Doc, +Refs, -Pairs
            bibtex_error/3          % +Log, -Line, -Message
          ]).
:- meta_predicate command_arguments(+, 1, -).
:- use_module(library(lists)).
:- use_module(library(pairs)).
:- use_module(library(apply)).
:- use_module(library(process)).
:- use_module(library(readutil)).
:- use_module(library(filesex)).
:- use_module(library(strings)).
:- use_module(library(porter_stem)).        % unaccent_atom/2
:- use_module(lc_model).

style({|string||
ENTRY { author editor title year date abstract } { } { }
INTEGERS { i n }
STRINGS { s }
FUNCTION {names}
{ 's :=
  s num.names$ #1 + 'n :=
  #1 'i :=
  { i n < }
  { "N" s i "{vv }{ll}" format.name$ * write$ newline$
    i #1 + 'i := }
  while$
}
FUNCTION {default.type}
{ "K" cite$ * write$ newline$
  author empty$
    { editor empty$ { } { editor names } if$ }
    { author names }
  if$
  "Y" year empty$
    { date empty$ { "" } { date #1 #4 substring$ } if$ }
    { year }
  if$ * write$ newline$
  "T" title empty$ { "" } { title } if$ * write$ newline$
  "A" write$ abstract empty$ { } { abstract write$ } if$ newline$
}
READ
ITERATE {call.type$}
|}).

:- dynamic
    cache/5,                        % File, Time, Refs, Abstracts, Problem
    failure/4.                      % File, Time, Error, When

%!  bib_refs(+File, -Refs, -Problem)
%   Refs is a list of ref(Key, Names, Year, Title, SearchText), sorted by
%   first author and year. Problem is none, or the first error found by
%   BibTeX, which skips the wrong entry and goes on. The file is read again
%   only when it has changed. An error, if BibTeX itself does not work: it is
%   tried again after ten seconds, not at every change of the document.

bib_refs(File, Refs, Problem) :-
    cached_bib(File, Refs, _, Problem).

%!  bib_abstracts(+File, -Pairs)
%   Pairs ref(...)-Abstract, in the same order. Abstract is "" if there is none.

bib_abstracts(File, Pairs) :-
    cached_bib(File, Refs, Abstracts, _),
    pairs_keys_values(Pairs, Refs, Abstracts).

cached_bib(File, Refs, Abstracts, Problem) :-
    time_file(File, Time),
    (   cache(File, Time, Refs0, Abstracts0, Problem0)
    ->  true
    ;   failure(File, Time, Error, When), get_time(Now), Now-When < 10
    ->  throw(Error)
    ;   retractall(failure(_, _, _, _)),
        catch(read_bib(File, Refs0, Abstracts0, Problem0), Error, failed(File, Time, Error)),
        retractall(cache(_, _, _, _, _)),
        assertz(cache(File, Time, Refs0, Abstracts0, Problem0))
    ),
    Refs = Refs0,
    Abstracts = Abstracts0,
    Problem = Problem0.

failed(File, Time, Error) :-
    get_time(Now),
    assertz(failure(File, Time, Error, Now)),
    throw(Error).

read_bib(File, Refs, Abstracts, Problem) :-
    (   absolute_file_name(path(bibtex), Exe,
                           [access(execute), extensions(['', exe]), file_errors(fail)])
    ->  true
    ;   existence_error(program, bibtex)
    ),
    setup_call_cleanup(
        ( tmp_file(logicalcompose, Tmp), make_directory(Tmp) ),
        ( in(Tmp, 'refs.bib', Bib), copy_lines(File, Bib),
          in(Tmp, 'list.bst', Bst), style(Style), write_text(Bst, Style),
          in(Tmp, 'list.aux', Aux),
          write_text(Aux, "\\citation{*}\n\\bibstyle{list}\n\\bibdata{refs}\n"),
          run_bibtex(Exe, Tmp, Log, S)
        ),
        delete_directory_and_contents(Tmp)),
    split_string(S, "\n", "\r", Lines0),
    join_broken(Lines0, Lines),
    phrase(refs(Refs0), Lines),
    map_list_to_pairs(sort_key, Refs0, Pairs),
    keysort(Pairs, Sorted),
    pairs_values(Sorted, RefPairs),
    pairs_keys_values(RefPairs, Refs, Abstracts),
    (   bibtex_error(Log, N, What)
    ->  format(string(Problem), "line ~w: ~w", [N, What])
    ;   Problem = none
    ).

in(Dir, Name, Path) :- directory_file_path(Dir, Name, Path).

%   MiKTeX counts a Windows end of line as two lines in its messages

copy_lines(File, Copy) :-
    read_file_to_string(File, S, [encoding(octet)]),
    split_string(S, "\n", "\r", Lines),
    atomic_list_concat(Lines, '\n', Text),
    setup_call_cleanup(open(Copy, write, Out, [encoding(octet), newline(posix)]),
                       write(Out, Text),
                       close(Out)).

write_text(File, S) :-
    setup_call_cleanup(open(File, write, Out, [encoding(utf8), newline(posix)]),
                       write(Out, S),
                       close(Out)).

%   S is the list it writes, which is there also when it finds errors

run_bibtex(Exe, Dir, Log, S) :-
    setup_call_cleanup(
        process_create(Exe, [list],
                       [ cwd(Dir), stdin(null), stdout(pipe(Out)),
                         stderr(pipe(Out)), process(Pid), window(false) ]),
        ( set_stream(Out, encoding(octet)),
          read_string(Out, _, Log) ),
        close(Out)),
    process_wait(Pid, Status),
    in(Dir, 'list.bbl', Bbl),
    (   exists_file(Bbl)
    ->  read_file_to_string(Bbl, S, [encoding(utf8)])
    ;   normalize_space(string(Said), Log),
        throw(error(format('BibTeX failed (~w): ~w', [Status, Said]), _))
    ).

%   For example "I was expecting a `,' or a `}'---line 3 of file refs.bib"
bibtex_error(Log, N, What) :-
    split_string(Log, "\n", "\r", Lines),
    member(L, Lines),
    sub_string(L, B, _, A, "---line "),
    !,
    sub_string(L, 0, B, _, What),
    sub_string(L, _, A, 0, Where),
    split_string(Where, " ", "", [N|_]).

%   BibTeX breaks long lines; what follows starts with two spaces
join_broken([L1,L2|Ls], Joined) :-
    string_concat("  ", Rest, L2),
    !,
    atomics_to_string([L1, " ", Rest], L),
    join_broken([L|Ls], Joined).
join_broken([L|Ls], [L|Js]) :- join_broken(Ls, Js).
join_broken([], []).

refs([ref(Key, Names, Year, Title, Search)-Abstract|Rs]) -->
    field("K", Key),
    !,
    names(Names0), field("Y", Year), field("T", Title0), field("A", Abstract0),
    { maplist(plain, Names0, Names),
      plain(Title0, Title),
      plain(Abstract0, Abstract),
      atomics_to_string([Key, Year, Title|Names], ' ', All),
      fold(All, Search) },
    refs(Rs).
refs(Rs) --> [_], !, refs(Rs).
refs([]) --> [].

atomics_to_string(Parts, Sep, S) :-
    atomic_list_concat(Parts, Sep, A),
    atom_string(A, S).

names([N|Ns]) --> field("N", N), !, names(Ns).
names([]) --> [].

field(Tag, Value) --> [L], { string_concat(Tag, Value, L) }.

%   Readable text from LaTeX: no braces, accents or commands
plain(S0, S) :-
    string_codes(S0, Cs0),
    phrase(plain(Cs), Cs0),
    string_codes(S1, Cs),
    normalize_space(string(S), S1).

plain(Cs) --> "\\", accent, !, plain(Cs).
plain([C|Cs]) --> "\\", [C], { \+ code_type(C, alpha) }, !, plain(Cs).
plain(Cs) --> "\\", !, plain(Cs).
plain([0'\s|Cs]) --> "~", !, plain(Cs).
plain(Cs) --> [C], { memberchk(C, `{}$`) }, !, plain(Cs).
plain([C|Cs]) --> [C], !, plain(Cs).
plain([]) --> [].

accent --> [C], { memberchk(C, `"'\`^~=.`) }.
accent, [E] --> [C, E], { memberchk(C, `cvuHkrbd`), memberchk(E, ` {`) }.

%   Lower case without accents, to compare
fold(S0, S) :-
    string_lower(S0, L),
    atom_string(A0, L),
    (   unaccent_atom(A0, A) -> true ; A = A0 ),
    atom_string(A, S).

sort_key(ref(Key, Names, Year, _, _)-_, F-Year) :-
    (   Names = [N|_] -> true ; N = Key ),
    fold(N, F).

%!  ref_label(+Ref, -Label)
%   Names, year, title and key, on one line

ref_label(ref(Key, Names, Year, Title, _), Label) :-
    short_names(Names, Who),
    exclude(==(""), [Who, Year], Parts),
    atomics_to_string(Parts, ' ', Head),
    format(string(Label), "~w. ~w [~w]", [Head, Title, Key]).

short_names([], "").
short_names([A], A) :- !.
short_names([A,"others"], S) :- !, string_concat(A, " et al.", S).
short_names([A,B], S) :- !, format(string(S), "~w and ~w", [A, B]).
short_names([A|_], S) :- string_concat(A, " et al.", S).

%!  ref_matches(+Words, +Ref)
%   Every word is found in the key, the names, the year or the title

search_words(Text, Words) :-
    fold(Text, F),
    split_string(F, " ", " \t", Ws),
    exclude(==(""), Ws, Words).

ref_matches(Words, ref(_, _, _, _, Search)) :-
    forall(member(W, Words), once(sub_string(Search, _, _, _, W))).

%!  cited_keys(+LaTeX, -Keys)
%   Keys in \cite{...}, \citep[...]{...}, \nocite{...}, without comments

cited_keys(Text, Keys) :-
    command_arguments(Text, cites, Pairs),
    pairs_values(Pairs, Keys).

cites(Name) :-
    once(sub_string(Name, _, _, _, "cite")).

%!  command_arguments(+LaTeX, :Test, -Pairs)
%   Name-Argument for the commands whose name, in lower case, passes Test. An
%   argument like {a,b} gives two pairs. Comments are left out.

command_arguments(Text, Test, Pairs) :-
    split_string(Text, "\n", "", Lines),
    maplist(uncomment, Lines, Codes),
    append(Codes, All),
    phrase(arguments(Test, Pairs), All).

uncomment(Line, Codes) :-
    string_codes(Line, Cs),
    phrase(code_part(Codes), Cs, _).

code_part([0'\\,C|Cs]) --> "\\", [C], !, code_part(Cs).
code_part([]) --> "%", !.
code_part([C|Cs]) --> [C], !, code_part(Cs).
code_part([0'\n]) --> [].

arguments(Test, Pairs) -->
    "\\", letters(Codes),
    { Codes \== [], string_codes(Name0, Codes), string_lower(Name0, Name),
      call(Test, Name) },
    ( "*" -> [] ; [] ), options, "{", until_brace(Arg),
    !,
    { string_codes(S, Arg),
      split_string(S, ",", " \t\n", Ks),
      findall(Name-K, ( member(K, Ks), K \== "" ), Ps),
      append(Ps, Rest, Pairs) },
    arguments(Test, Rest).
arguments(Test, Pairs) --> "\\", [_], !, arguments(Test, Pairs).
arguments(Test, Pairs) --> [_], !, arguments(Test, Pairs).
arguments(_, []) --> [].

letters([C|Cs]) --> [C], { code_type(C, alpha) }, !, letters(Cs).
letters([]) --> [].

options --> blanks, "[", !, until_bracket, options.
options --> blanks.

blanks --> [C], { memberchk(C, ` \t\n`) }, !, blanks.
blanks --> [].

until_bracket --> "]", !.
until_bracket --> [_], until_bracket.

until_brace([]) --> "}", !.
until_brace([C|Cs]) --> [C], until_brace(Cs).

%!  unknown_citations(+Doc, +Refs, -Pairs)
%   Pairs Id-Key, in text order, for keys that are not in the .bib file

unknown_citations(Doc, Refs, Pairs) :-
    findall(K, member(ref(K, _, _, _, _), Refs), Known),
    doc_order(Doc, Ids),
    findall(Id-K,
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, _, Title, Text, _, _)),
              member(S, [Title, Text]),
              cited_keys(S, Ks),
              member(K, Ks),
              K \== "*",
              \+ memberchk(K, Known) ),
            Pairs).
