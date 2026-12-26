/*  LogicalCompose: from a place in the PDF to a line of an idea, and back.

    LaTeX writes where each line of the .tex went (-synctex=1); the program
    synctex, which comes with it, answers the questions. Places are in points
    of 1/72 inch, from the top left corner of the page. No graphics here.

    Files is the folder where compile_tex/4 left article.tex, article.pdf and
    article.synctex.gz: those of the last PDF, while the .tex next to the
    project may already be another one.
*/
:- module(lc_synctex,
          [ pdf_pages/3,            % +Files, +Dpi, -Pages
            pdf_place/5,            % +Files, +Id, +Text, +K, -Place
            pdf_line/6              % +Files, +Doc, +Page, +X, +Y, -Found
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(aggregate)).
:- use_module(library(filesex)).
:- use_module(library(readutil)).
:- use_module(library(zlib)).
:- use_module(library(utf8)).
:- use_module(lc_model).
:- use_module(lc_latex).

%!  pdf_pages(+Files, +Dpi, -Pages)
%   Pages is a list of page(File, Width, Height), in pixels

pdf_pages(Files, Dpi, Pages) :-
    run_program(pdftocairo, ['-png', '-r', Dpi, 'article.pdf', page],
                Files, Status, Log),
    (   Status == exit(0)
    ->  true
    ;   throw(error(process_error(pdftocairo, Status), context(_, Log)))
    ),
    directory_files(Files, Names),
    findall(N-page(File, W, H),
            ( member(Name, Names),
              atom_concat('page-', Rest, Name),
              atom_concat(Digits, '.png', Rest),
              atom_number(Digits, N),
              directory_file_path(Files, Name, File),
              png_size(File, W, H) ),
            Pairs0),
    keysort(Pairs0, Pairs),
    findall(P, member(_-P, Pairs), Pages).

%   The size is at the start of a PNG, so the image need not be loaded

png_size(File, W, H) :-
    setup_call_cleanup(open(File, read, In, [type(binary)]),
                       ( read_bytes(In, 16, _), read_word(In, W), read_word(In, H) ),
                       close(In)).

read_bytes(In, N, Bytes) :-
    length(Bytes, N),
    maplist(get_byte(In), Bytes).

read_word(In, Word) :-
    read_bytes(In, 4, [A, B, C, D]),
    Word is A<<24 + B<<16 + C<<8 + D.

%!  pdf_place(+Files, +Id, +Text, +K, -Place) is semidet.
%
%   Place is place(Page, X, Y, W, H), the rectangle of line K of the text of
%   an idea. Fails if the idea is not in the PDF. Text is the present one; if
%   the line changed after the PDF, the start of the idea is taken.

pdf_place(Files, Id, Text, K, Place) :-
    idea_lines(Files, Id, First, Lines),
    text_lines(Text, TextLines),
    (   nth1(K, TextLines, Line), Line \== "",
        findall(N0, ( nth1(N0, Lines, Line), N0 > 1 ), Ns),
        Ns \== []
    ->  (   member(I, Ns), I > K            % lines are only added before it ...
        ->  true
        ;   last(Ns, I)                     % ... or some were, since the PDF
        )
    ;   nth1(I, Lines, L), L \== "", \+ string_concat("%", _, L)
    ->  true
    ),
    N is First+I-1,
    source_name(Files, Source),
    format(atom(Input), '~d:0:~w', [N, Source]),
    synctex(Files, [view, '-i', Input, '-o', 'article.pdf'], Answer),
    findall(P-box(X, Y, W, H), answer_box(Answer, P, X, Y, W, H), Boxes),
    Boxes = [Page-_|_],
    findall(B, member(Page-B, Boxes), OnPage),
    aggregate_all(min(X), member(box(X, _, _, _), OnPage), X1),
    aggregate_all(min(T), ( member(box(_, Y, _, H), OnPage), T is Y-H ), Y1),
    aggregate_all(max(R), ( member(box(X, _, W, _), OnPage), R is X+W ), X2),
    aggregate_all(max(Y), member(box(_, Y, _, _), OnPage), Y2),
    W1 is X2-X1, H1 is Y2-Y1,
    Place = place(Page, X1, Y1, W1, H1).

%!  pdf_line(+Files, +Doc, +Page, +X, +Y, -Found) is semidet.
%
%   Found is line(Id, K), where K is a line of the text of the idea in Doc,
%   or 0 if the place comes from its title or its environment; or outside,
%   for what is not in an idea, such as the list of the references.

pdf_line(Files, Doc, Page, X, Y, Found) :-
    format(atom(Output), '~d:~2f:~2f:article.pdf', [Page, X, Y]),
    synctex(Files, [edit, '-o', Output], Answer),
    member("Line"-NS, Answer),
    number_string(N, NS),
    !,
    source_name(Files, Source),
    (   member("Input"-Input, Answer),
        same_name(Input, Source),
        tex_file(Files, Tex),
        tex_nodes(Tex, Nodes),
        member(First-Id, Nodes), First =< N,
        !,
        doc_node(Doc, Id, node(_, _, _, Text, _, _))
    ->  idea_lines(Files, Id, First, Lines),
        I is N-First+1,
        text_lines(Text, TextLines),
        (   nth1(I, Lines, Line), Line \== "",
            findall(K0, nth1(K0, TextLines, Line), Ks),
            Ks \== []
        ->  (   aggregate_all(max(K0), ( member(K0, Ks), K0 < I ), K)
            ->  true
            ;   Ks = [K|_]
            )
        ;   K = 0
        ),
        Found = line(Id, K)
    ;   Found = outside
    ).

tex_file(Files, Tex) :-
    directory_file_path(Files, 'article.tex', Tex).

%   The lines of an idea in the .tex; the first one is its comment

idea_lines(Files, Id, First, Lines) :-
    tex_file(Files, Tex),
    tex_nodes(Tex, Nodes),                  % the last one first
    (   append(_, [Next-_, First-Id|_], Nodes)
    ->  true
    ;   Nodes = [First-Id|_], Next = inf
    ),
    read_file_to_string(Tex, S, [encoding(utf8)]),
    text_lines(S, All),
    findall(L, ( nth1(N, All, L), N >= First, N < Next ), Lines).

text_lines(Text, Lines) :-
    split_string(Text, "\n", " \t\r", Lines).

%   The name of the .tex as LaTeX wrote it, which synctex wants

source_name(Files, Source) :-
    directory_file_path(Files, 'article.synctex.gz', File),
    setup_call_cleanup(gzopen(File, read, In, [encoding(utf8)]),
                       source_line(In, Source),
                       close(In)).

source_line(In, Source) :-
    read_line_to_string(In, Line),
    Line \== end_of_file,
    (   string_concat("Input:", Rest, Line)
    ->  once(sub_string(Rest, _, _, A, ":")),
        sub_string(Rest, _, A, 0, Source)   % the first one is the .tex itself
    ;   source_line(In, Source)
    ).

same_name(A0, B0) :-
    plain_name(A0, A), plain_name(B0, B),
    A == B.

plain_name(Name0, Name) :-
    split_string(Name0, "/\\", "", Parts0),
    exclude(==("."), Parts0, Parts),
    atomic_list_concat(Parts, /, Name1),
    downcase_atom(Name1, Name).

%   The answer of synctex as a list of Key-Value, both strings

synctex(Files, Args, Answer) :-
    run_program(synctex, Args, Files, _, Log0),
    string_codes(Log0, Bytes),
    (   phrase(utf8_codes(Cs), Bytes) -> string_codes(Log, Cs) ; Log = Log0 ),
    split_string(Log, "\n", "\r", Lines),
    findall(Key-Value,
            ( member(L, Lines),
              once(sub_string(L, B, 1, A, ":")),
              sub_string(L, 0, B, _, Key),
              sub_string(L, _, A, 0, Value) ),
            Answer).

answer_box(Answer, Page, X, Y, W, H) :-
    append(_, ["Page"-PS|Rest], Answer),
    number_string(Page, PS),
    box_values(["h"-X, "v"-Y, "W"-W0, "H"-H0], Rest),
    (   ( W0 > 800 ; H0 > 1000 )            % larger than the page: an image,
    ->  W = 200, H = 12                     % which has its original size here
    ;   W = W0, H = H0
    ).

box_values([], _).
box_values([Key-N|Pairs], Answer) :-
    memberchk(Key-S, Answer),
    number_string(N, S),
    box_values(Pairs, Answer).
