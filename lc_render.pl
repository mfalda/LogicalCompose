/*  LogicalCompose: the text boxes as LaTeX renders them.

    The whole article is compiled in one run, with its own preamble, so that
    numbers, \ref and \cite are right. The package preview puts each idea on
    a page of its own, cut to its size, and pdftocairo (part of MiKTeX and of
    TeX Live) turns the pages into images without a background, so that the
    colour of the box is seen.
*/
:- module(lc_render,
          [ render_key/3,           % +Doc, +Context, -Key
            render_doc/5            % +Doc, +Context, +Width, -Dir, -Results
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(readutil)).
:- use_module(library(filesex)).
:- use_module(lc_model).
:- use_module(lc_latex).
:- use_module(lc_bib).
:- use_module(lc_article).
:- use_module(lc_variables).
:- use_module(lc_links).

%   Context is context(ProjectFile, BibFile, Article, Variables): the files may be
%   none, Article is as in lc_article and Variables as in lc_variables.

%!  render_key(+Doc, +Context, -Key)
%   The same key means the same images: moving a node without changing the
%   order, for example, needs no new run.

render_key(Doc, context(Project, Bib, Article, Variables), Key) :-
    parts(Doc, Parts),
    (   Project \== none, project_preamble(Project, Pre), exists_file(Pre)
    ->  time_file(Pre, T1)
    ;   T1 = none
    ),
    (   Bib \== none, exists_file(Bib) -> time_file(Bib, T2) ; T2 = none ),
    Article = article(_, _, Template, _),
    Key = key(Parts, Project, T1, Bib, T2, Template, Variables).

parts(Doc0, Parts) :-
    doc_without_links(Doc0, Doc),
    doc_order(Doc, Ids),
    findall(part(Id, Kind, Text, LaTeX),
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, Kind, _, Text, _, _)),
              node_latex(Doc, Id, LaTeX0),
              (   Kind == abstract
              ->  abstract_heading(Heading),
                  string_concat(Heading, LaTeX0, LaTeX)
              ;   LaTeX = LaTeX0
              ) ),
            Parts).

%   The environment of some classes prints nothing where it is written

abstract_heading("{\\centering\\bfseries\\providecommand\\abstractname{Abstract}\c
    \\abstractname\\par}\\smallskip\n").

%!  render_doc(+Doc, +Context, +Width, -Dir, -Results)
%
%   Results is a list, in text order, of Id-image(PngFile), Id-empty or
%   Id-failed(Message). A column of text is Width pixels wide in the images.
%   They are in the temporary folder Dir, which the caller must delete.
%   An idea with an error is left out and the others are compiled again.

render_doc(Doc, Context, Width, Dir, Results) :-
    parts(Doc, Parts),
    tmp_file(logicalcompose, Dir),
    make_directory(Dir),
    catch(render_parts(Parts, Context, Width, Dir, Results), E,
          ( delete_directory_and_contents(Dir), throw(E) )).

render_parts(Parts, Context, Width, Dir, Results) :-
    prepare(Context, Dir, Env, HasBib),
    Context = context(_, _, Article, Variables),
    attempt(6, Parts, Env, s(Article, Variables, HasBib), Dir, [], Failed),
    include(shown(Failed), Parts, Shown),
    (   Shown == []
    ->  Pngs = []
    ;   pages(Dir, Width, Pngs)
    ),
    results(Parts, Failed, Pngs, Results).

prepare(context(Project, Bib, _, _), Dir, Env, HasBib) :-
    directory_file_path(Dir, 'preamble.tex', Copy),
    (   Project \== none, project_preamble(Project, Pre), exists_file(Pre)
    ->  copy_file(Pre, Copy)
    ;   default_preamble(P),
        write_file(Copy, P)
    ),
    (   Project \== none                    % images and files used by the text
    ->  file_directory_name(Project, Home0),
        prolog_to_os_filename(Home0, Home),
        path_separator(Sep),
        atomic_list_concat(['.', Home, ''], Sep, Path),
        Env = ['TEXINPUTS'=Path]
    ;   Env = []
    ),
    (   Bib \== none, exists_file(Bib)
    ->  directory_file_path(Dir, 'refs.bib', Refs),
        copy_file(Bib, Refs),
        HasBib = true
    ;   HasBib = false
    ).

path_separator(Sep) :-
    (   current_prolog_flag(windows, true) -> Sep = ';' ; Sep = ':' ).

attempt(N, Parts, Env, Settings, Dir, Failed0, Failed) :-
    include(shown(Failed0), Parts, Shown),
    (   Shown == []
    ->  Failed = Failed0
    ;   directory_file_path(Dir, 'view.tex', Tex),
        view_tex(Parts, Failed0, Settings, Dir, S),
        write_file(Tex, S),
        latexmk(Dir, 'view.tex', '.', Env, Status, Log),
        (   Status == exit(0)
        ->  Failed = Failed0
        ;   log_error(Log, Tex, Id, Msg),
            (   N > 1, Id > 0, \+ memberchk(Id-_, Failed0)
            ->  N1 is N-1,
                attempt(N1, Parts, Env, Settings, Dir, [Id-Msg|Failed0], Failed)
            ;   findall(I-Msg, member(part(I, _, _, _), Shown), Rest),
                append(Failed0, Rest, Failed)
            )
        )
    ).

shown(_, part(_, text, Text, _)) :-
    split_string(Text, "", " \t\r\n", [""]),
    !,
    fail.
shown(Failed, part(Id, _, _, _)) :-
    \+ memberchk(Id-_, Failed).

view_tex(Parts, Failed, s(Article, Variables, HasBib), Dir, S) :-
    include(shown(Failed), Parts, Shown),
    maplist(part_tex, Shown, Bodies),
    atomic_list_concat(Bodies, Body),
    (   HasBib == true, cited_keys(Body, [_|_])
    ->  bibliography_lines(Dir, Article, Refs)
    ;   Refs = ""
    ),
    floats_in_place(Floats),
    class_tex(Article, Class),
    variables_tex(Variables, Definitions),
    format(string(S),
           "~w\\input{preamble.tex}~n\\usepackage[active,tightpage]{preview}~n\c
            \\setlength\\PreviewBorder{4pt}~n~w~w\\begin{document}~n\c
            \\typeout{lc-width=\\the\\columnwidth}~n~w~w\\end{document}~n",
           [Class, Floats, Definitions, Body, Refs]).

%   A float is not allowed in a preview: figures and tables stay where they
%   are written. All the kinds of float of LaTeX go through \@xfloat.

floats_in_place("\\makeatletter\n\c
    \\def\\@xfloat#1[#2]{\\par\\medskip\\begingroup\\def\\@captype{#1}\c
    \\setlength\\parindent{0pt}}\n\c
    \\def\\end@float{\\par\\endgroup\\medskip}\n\c
    \\let\\end@dblfloat\\end@float\n\c
    \\makeatother\n").

bibliography_lines(Dir, Article, S) :-
    directory_file_path(Dir, 'preamble.tex', Pre),
    bibliography_style(Pre, Article, Style),
    format(string(S), "~s\\bibliography{refs}~n", [Style]).

part_tex(part(Id, _, _, LaTeX), S) :-
    format(string(S),
           "% [node ~d]~n\\begin{preview}~n~w~n\\end{preview}~n~n",
           [Id, LaTeX]).

pages(Dir, Width, Pngs) :-
    column_width(Dir, Points),
    Dpi is Width*72.27/(Points+8),          % the border is 4pt on each side
    format(atom(R), '~2f', [Dpi]),          % one scale: letters of one size
    run_program(pdftocairo, ['-png', '-transp', '-r', R, 'view.pdf', page],
                Dir, Status, Log),
    (   Status == exit(0)
    ->  true
    ;   throw(error(process_error(pdftocairo, Status), context(_, Log)))
    ),
    directory_files(Dir, Files),
    findall(N-F, ( member(F, Files), page_number(F, N) ), Pairs),
    keysort(Pairs, Sorted),
    findall(P, ( member(_-F, Sorted), directory_file_path(Dir, F, P) ), Pngs).

column_width(Dir, Points) :-
    directory_file_path(Dir, 'view.log', File),
    read_file_to_string(File, Log, [encoding(octet)]),
    sub_string(Log, B, _, _, "lc-width="),
    !,
    Start is B+9,
    sub_string(Log, Start, _, 0, Rest),
    split_string(Rest, "p", "", [Number|_]),
    number_string(Points, Number).

page_number(File, N) :-
    atom_concat('page-', Rest, File),
    atom_concat(Digits, '.png', Rest),
    atom_number(Digits, N).

results([], _, _, []).
results([Part|Parts], Failed, Pngs, [Id-R|Rs]) :-
    Part = part(Id, _, _, _),
    (   memberchk(Id-Msg, Failed)
    ->  R = failed(Msg), Rest = Pngs
    ;   \+ shown(Failed, Part)
    ->  R = empty, Rest = Pngs
    ;   Pngs = [Png|Rest]
    ->  R = image(Png)
    ;   R = failed("no page for this text"), Rest = []
    ),
    results(Parts, Failed, Rest, Rs).
