/*  LogicalCompose: references from a .bib file.

    BibTeX itself reads the file, through a small style that lists the entries
    instead of formatting them. This way @string, crossref, nested braces and
    names are understood exactly as they will be when the PDF is made.
*/
:- module(lc_bib,
          [ bib_refs/3, % +BibFile, -Refs, -Problem
            bib_abstracts/2, % +BibFile, -Pairs
            bib_pdf_file/3, % +BibFile, +FileField, -PdfFile
            bib_sources/4, % +BibFile, +Keys, +ContextText, -Sources
            ref_label/2, % +Ref, -String
            ref_matches/2, % +Words, +Ref
            search_words/2, % +Text, -Words
            cited_keys/2, % +LaTeX, -Keys
            command_arguments/3, % +LaTeX, :Test, -Pairs
            unknown_citations/3, % +Doc, +Refs, -Pairs
            unexplained_table_citations/3, % +Doc, +Refs, -Pairs
            bibtex_error/3 % +Log, -Line, -Message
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
ENTRY { author editor title year date abstract file pdf } { } { }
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
  "F" write$ file empty$ { pdf empty$ { } { pdf write$ } if$ } { file write$ } if$ newline$
}
READ
ITERATE {call.type$}
|}).

:- dynamic
    cache/6, % File, Time, Refs, Abstracts, Files, Problem
    failure/4, % File, Time, Error, When
    pdf_cache/4. % PdfFile, Mode, Time, Text

%!  bib_refs(+File, -Refs, -Problem)
%   Refs is a list of ref(Key, Names, Year, Title, SearchText), sorted by
%   first author and year. Problem is none, or the first error found by
%   BibTeX, which skips the wrong entry and goes on. The file is read again
%   only when it has changed. An error, if BibTeX itself does not work: it is
%   tried again after ten seconds, not at every change of the document.

bib_refs(File, Refs, Problem) :-
    cached_bib(File, Refs, _, _, Problem).

%!  bib_abstracts(+File, -Pairs)
%   Pairs ref(...)-Abstract, in the same order. If the entry has no abstract
%   in the .bib file, but points to a local PDF, its first page is used.

bib_abstracts(File, Pairs) :-
    cached_bib(File, Refs, Abstracts, Files, _),
    maplist(entry_abstract(File), Refs, Abstracts, Files, Pairs).

entry_abstract(Bib, Ref, Abstract, FileField, Ref-Text) :-
    ( Abstract \== ""
    -> Text = Abstract
    ; bib_pdf_file(Bib, FileField, Pdf),
        pdf_text_cached(Pdf, first, Page),
        Page \== ""
    -> Text = Page
    ; Text = ""
    ).

cached_bib(File, Refs, Abstracts, Files, Problem) :-
    time_file(File, Time),
    ( cache(File, Time, Refs0, Abstracts0, Files0, Problem0)
    -> true
    ; failure(File, Time, Error, When), get_time(Now), Now-When < 10
    -> throw(Error)
    ; retractall(failure(_, _, _, _)),
        catch(read_bib(File, Refs0, Abstracts0, Files0, Problem0), Error, failed(File, Time, Error)),
        retractall(cache(_, _, _, _, _, _)),
        assertz(cache(File, Time, Refs0, Abstracts0, Files0, Problem0))
    ),
    Refs = Refs0,
    Abstracts = Abstracts0,
    Files = Files0,
    Problem = Problem0.

failed(File, Time, Error) :-
    get_time(Now),
    assertz(failure(File, Time, Error, Now)),
    throw(Error).

read_bib(File, Refs, Abstracts, Files, Problem) :-
    ( absolute_file_name(path(bibtex), Exe,
                         [access(execute), extensions(['', exe]), file_errors(fail)])
    -> true
    ; existence_error(program, bibtex)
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
    phrase(refs(Entries0), Lines),
    map_list_to_pairs(sort_key, Entries0, Pairs),
    keysort(Pairs, Sorted),
    pairs_values(Sorted, Entries),
    unpack_entries(Entries, Refs, Abstracts, Files),
    ( bibtex_error(Log, N, What)
    -> format(string(Problem), "line ~w: ~w", [N, What])
    ; Problem = none
    ).

unpack_entries([], [], [], []).
unpack_entries([entry(R, A, F)|Es], [R|Rs], [A|As], [F|Fs]) :-
    unpack_entries(Es, Rs, As, Fs).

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

refs([entry(ref(Key, Names, Year, Title, Search), Abstract, File0)|Rs]) -->
    field("K", Key),
    !,
    names(Names0), field("Y", Year), field("T", Title0), field("A", Abstract0), field("F", File0),
    { maplist(plain, Names0, Names),
      plain(Title0, Title),
      plain(Abstract0, Abstract),
      atomics_to_string([Key, Year, Title|Names], ' ', All),
      fold(All, Search) },
    refs(Rs).
refs(Rs) --> [_], !, refs(Rs).
refs([]) --> [].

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

sort_key(entry(ref(Key, Names, Year, _, _), _, _), F-Year) :-
    ( Names = [N|_] -> true ; N = Key ),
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

%!  unexplained_table_citations(+Doc, +Refs, -Pairs)
%   Pairs Id-Key, in text order, for known keys that a table cites while no
%   other idea of the article discusses them

unexplained_table_citations(Doc, Refs, Pairs) :-
    findall(K, member(ref(K, _, _, _, _), Refs), Known),
    doc_order(Doc, Ids),
    findall(K,
            ( member(Id0, Ids),
              doc_node(Doc, Id0, node(_, Kind0, T0, S0, _, _)),
              Kind0 \== 'table',
              member(P0, [T0, S0]),
              cited_keys(P0, Ks0),
              member(K, Ks0) ),
            Discussed0),
    list_to_set(Discussed0, Discussed),
    findall(Id-K,
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, 'table', Title, Text, _, _)),
              member(S, [Title, Text]),
              cited_keys(S, Ks),
              member(K, Ks),
              K \== "*",
              memberchk(K, Known),
              \+ memberchk(K, Discussed) ),
            Pairs0),
    list_to_set(Pairs0, Pairs).

%!  bib_pdf_file(+BibFile, +FileField, -PdfFile) is semidet.
%   Resolves a local PDF from a BibTeX "file" (or "pdf") field, supporting
%   plain relative or absolute paths and Zotero, JabRef and Mendeley triplets
%   (Description:Path:Type, separated by ";", with \: and \\ escapes).

bib_pdf_file(BibFile, Field0, PdfFile) :-
    Field0 \== "",
    strip_braces(Field0, Field),
    Field \== "",
    file_directory_name(BibFile, Dir),
    string_codes(Field, Cs),
    phrase(attachments(Entries), Cs),
    member(Entry0, Entries),
    strip_braces(Entry0, Entry),
    Entry \== "",
    string_codes(Entry, ECs),
    phrase(colon_parts(Parts), ECs),
    candidate_pdf_path(Parts, RawPath),
    resolve_pdf(Dir, RawPath, PdfFile),
    !.

strip_braces(S0, S) :-
    split_string(S0, "", " \t\r\n", [S1]),
    ( string_concat("{", Rest, S1), string_concat(Inner, "}", Rest)
    -> strip_braces(Inner, S)
    ; S = S1
    ).

attachments([A|As]) --> attachment_chars(Cs), ";", !, { string_codes(A, Cs) }, attachments(As).
attachments([A]) --> attachment_chars(Cs), { string_codes(A, Cs) }.

attachment_chars([0'\\, C|Cs]) --> "\\", [C], !, attachment_chars(Cs).
attachment_chars([C|Cs]) --> [C], { C \== 0'; }, !, attachment_chars(Cs).
attachment_chars([]) --> [].

colon_parts([P|Ps]) --> colon_chars(Cs), ":", !, { string_codes(P, Cs) }, colon_parts(Ps).
colon_parts([P]) --> colon_chars(Cs), { string_codes(P, Cs) }.

colon_chars([0':|Cs]) --> "\\:", !, colon_chars(Cs).
colon_chars([0'/|Cs]) --> "\\\\", !, colon_chars(Cs).
colon_chars([0'/|Cs]) --> "\\", [C], { C == 0'/ }, !, colon_chars(Cs).
colon_chars([C|Cs]) --> "\\", [C], { memberchk(C, `;{} &_`) }, !, colon_chars(Cs).
colon_chars([0'/|Cs]) --> "\\", !, colon_chars(Cs).
colon_chars([C|Cs]) --> [C], { C \== 0': }, !, colon_chars(Cs).
colon_chars([]) --> [].

candidate_pdf_path([_, Path0, Type], Path) :-
    !,
    split_string(Path0, "", " \t", [Path]),
    Path \== "",
    ( string_lower(Type, TL), sub_string(TL, _, _, _, "pdf")
    -> true
    ; is_pdf_name(Path)
    ).
candidate_pdf_path([Drive, Rest], Path) :-
    string_codes(Drive, [DC]),
    code_type(DC, alpha),
    !,
    format(string(Path0), "~w:~w", [Drive, Rest]),
    split_string(Path0, "", " \t", [Path]),
    is_pdf_name(Path).
candidate_pdf_path([Path0], Path) :-
    split_string(Path0, "", " \t", [Path]),
    is_pdf_name(Path).

is_pdf_name(Path) :-
    string_lower(Path, Low),
    sub_string(Low, _, 4, 0, ".pdf").

resolve_pdf(Dir, RawPath, PdfFile) :-
    ( Candidate = RawPath
    ; \+ sub_string(RawPath, 0, 1, _, "/"),
      \+ sub_string(RawPath, 1, 1, _, ":"),
      string_concat("/", RawPath, Candidate)
    ),
    atom_string(AtomPath, Candidate),
    catch(absolute_file_name(AtomPath, PdfFile, [relative_to(Dir), access(read), file_errors(fail)]), _, fail),
    exists_file(PdfFile),
    !.

%!  bib_sources(+BibFile, +Keys, +ContextText, -Sources)
%   Sources is a list of source(Ref, Kind, PromptText, FullText) for the cited
%   Keys present in BibFile, where Kind is pdf, abstract or none.

bib_sources(BibFile, Keys0, ContextText, Sources) :-
    list_to_set(Keys0, Keys),
    cached_bib(BibFile, Refs, Abstracts, Files, _),
    findall(Source,
            ( member(Key, Keys),
              nth1(I, Refs, Ref),
              Ref = ref(Key, _, _, _, _),
              nth1(I, Abstracts, Abstract),
              nth1(I, Files, FileField),
              entry_source(BibFile, Ref, Abstract, FileField, ContextText, Source) ),
            Sources).

entry_source(BibFile, Ref, Abstract, FileField, ContextText, Source) :-
    ( bib_pdf_file(BibFile, FileField, Pdf),
      pdf_text_cached(Pdf, full, Full),
      Full \== ""
    -> relevant_pdf_text(Full, ContextText, Excerpts),
        Source = source(Ref, pdf, Excerpts, Full)
    ; Abstract \== ""
    -> Source = source(Ref, abstract, Abstract, Abstract)
    ; Source = source(Ref, none, "", "")
    ).

pdf_text_cached(PdfFile, Mode, Text) :-
    catch(time_file(PdfFile, Time), _, fail),
    ( pdf_cache(PdfFile, Mode, Time, Cached)
    -> Text = Cached
    ; extract_pdf_text(PdfFile, Mode, Extracted),
        retractall(pdf_cache(PdfFile, Mode, _, _)),
        assertz(pdf_cache(PdfFile, Mode, Time, Extracted)),
        Text = Extracted
    ).

extract_pdf_text(PdfFile, Mode, Text) :-
    absolute_file_name(path(pdftotext), Exe, [access(execute), extensions(['', exe]), file_errors(fail)]),
    ( Mode == first
    -> Args = ['-enc', 'UTF-8', '-f', '1', '-l', '1', file(PdfFile), '-']
    ; Args = ['-enc', 'UTF-8', file(PdfFile), '-']
    ),
    setup_call_cleanup(
        process_create(Exe, Args, [stdin(null), stdout(pipe(Out)), stderr(null), process(Pid), window(false)]),
        ( set_stream(Out, encoding(utf8)), read_string(Out, _, Raw) ),
        close(Out)),
    process_wait(Pid, exit(0)),
    clean_pdf_text(Raw, Text).

clean_pdf_text(Raw, Text) :-
    split_string(Raw, "\n\f", "\r", Lines0),
    collapse_blanks(Lines0, Lines),
    atomic_list_concat(Lines, '\n', Text0),
    split_string(Text0, "", " \t\n", [Text]),
    !.
clean_pdf_text(_, "").

collapse_blanks([], []).
collapse_blanks([L|Ls], Out) :-
    ( split_string(L, "", " \t", [""])
    -> skip_empty(Ls, Rest),
        ( Rest == [] -> Out = [] ; Out = [""|Out1], collapse_blanks(Rest, Out1) )
    ; Out = [L|Out1],
        collapse_blanks(Ls, Out1)
    ).

skip_empty([L|Ls], Rest) :-
    split_string(L, "", " \t", [""]),
    !,
    skip_empty(Ls, Rest).
skip_empty(Rest, Rest).

%   Short PDFs pass through unchanged; from longer ones we keep the opening and
%   the passages that share the most word stems with ContextText, in paper order.

relevant_pdf_text(Full, _, Full) :-
    string_length(Full, L),
    L =< 8500,
    !.
relevant_pdf_text(Full, ContextText, Excerpts) :-
    split_string(Full, "\n", "", Lines),
    pdf_chunks(Lines, 1, "", Chunks),
    text_stems(ContextText, Stems),
    include(head_chunk, Chunks, Head),
    findall(NegScore-Idx,
            ( member(chunk(Idx, Body), Chunks),
              Idx > 2,
              chunk_score(Stems, Body, Score),
              NegScore is -Score ),
            Scored0),
    keysort(Scored0, Scored),
    take_first(8, Scored, Best),
    findall(Idx, ( member(chunk(Idx, _), Head) ; member(_-Idx, Best) ), Picked0),
    sort(Picked0, Picked),
    join_picked(Picked, 0, Chunks, Parts),
    atomics_to_string(Parts, Excerpts).

head_chunk(chunk(Idx, _)) :- Idx =< 2.

pdf_chunks([], Idx, Acc, Chunks) :-
    ( Acc == "" -> Chunks = [] ; Chunks = [chunk(Idx, Acc)] ).
pdf_chunks([Line|Lines], Idx, Acc0, Chunks) :-
    ( Acc0 == "" -> Acc1 = Line ; atomics_to_string([Acc0, "\n", Line], Acc1) ),
    string_length(Acc1, L),
    ( L >= 750, ( Line == "" ; L >= 950 )
    -> Chunks = [chunk(Idx, Acc1)|Rest],
        Idx1 is Idx+1,
        pdf_chunks(Lines, Idx1, "", Rest)
    ; pdf_chunks(Lines, Idx, Acc1, Chunks)
    ).

text_stems(Text, Stems) :-
    fold(Text, Low),
    split_string(Low, " \t\n\r.,;:!?()[]{}'\"`/-=\\$0123456789", "", Words),
    findall(Stem,
            ( member(W, Words),
              string_length(W, L), L >= 4,
              atom_string(A, W),
              ( catch(porter_stem(A, Stem), _, fail) -> true ; Stem = A ) ),
            Stems0),
    sort(Stems0, Stems).

chunk_score([], _, 0) :- !.
chunk_score(Stems, Body, Score) :-
    text_stems(Body, BodyStems),
    ord_intersection(Stems, BodyStems, Shared),
    length(Shared, Score).

take_first(0, _, []) :- !.
take_first(_, [], []) :- !.
take_first(N, [X|Xs], [X|Ys]) :-
    N1 is N-1,
    take_first(N1, Xs, Ys).

join_picked([], _, _, []).
join_picked([Idx|Idxs], Prev, Chunks, Parts) :-
    memberchk(chunk(Idx, Body), Chunks),
    ( Prev =:= 0 -> Parts = [Body|Rest]
    ; Idx =:= Prev+1 -> Parts = ["\n", Body|Rest]
    ; Parts = ["\n[...]\n", Body|Rest]
    ),
    join_picked(Idxs, Idx, Chunks, Rest).
