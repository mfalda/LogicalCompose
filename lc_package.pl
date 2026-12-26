/*  LogicalCompose: the article and all the files it needs, in one ZIP.

    The package has the .lcp, the .tex, the preamble, the .bib file and the
    files that the texts include. It is made from copies in a temporary
    folder: the project does not change. In the copies, the files that were
    outside the folder of the project go to "files", with new paths in the
    texts, so that the package works on another computer.
*/
:- module(lc_package,
          [ package/2               % +ZipFile, -Report
          ]).
:- use_module(library(lists)).
:- use_module(library(pairs)).
:- use_module(library(apply)).
:- use_module(library(filesex)).
:- use_module(library(zip)).
:- use_module(lc_session).
:- use_module(lc_latex).

%   LaTeX commands with a file, and the extensions they add if it has none

file_command("\\includegraphics", ['.pdf', '.png', '.jpg', '.jpeg']).
file_command("\\includepdf",      ['.pdf']).
file_command("\\lstinputlisting", []).
file_command("\\input",           ['.tex']).
file_command("\\include",         ['.tex']).

%!  package(+ZipFile, -Report)
%
%   Report is report(Names, Missing): the files in the package, and the paths
%   in the texts for which there is no file.

package(Zip, report(Names, Missing)) :-
    (   session_file(Project)
    ->  file_directory_name(Project, Home),
        file_base_name(Project, Base)
    ;   Project = none, Home = none,
        file_base_name(Zip, ZipName),
        file_name_extension(Name, _, ZipName),
        file_name_extension(Name, lcp, Base)
    ),
    session_doc(doc(Ns0, As, Ls)),
    foldl(node_files(Home), Ns0, Ns, Rewritten0, [], Found),
    append(Rewritten0, Rewritten),
    findall(P, member(missing(P), Found), Missing0),
    sort(Missing0, Missing),
    setup_call_cleanup(
        ( tmp_file(logicalcompose, Dir), make_directory(Dir) ),
        ( forall(member(file(Source, Target), Found),
                 copy_in(Source, Dir, Target)),
          copy_styles(Home, Dir),
          package_bib(Dir, Bib),
          directory_file_path(Dir, Base, Copy),
          package_preamble(Project, Copy),
          Doc = doc(Ns, As, Ls),
          session_save_copy(Copy, Doc, Rewritten, Bib),
          file_name_extension(Plain, _, Copy),
          file_name_extension(Plain, tex, Tex),
          session_article(Article),
          session_article_doc(Doc, Rewritten, ArticleDoc),
          export_tex(ArticleDoc, Bib, Article, Tex),
          files_in(Dir, '', Names),
          zip_files(Zip, Dir, Names)
        ),
        delete_directory_and_contents(Dir)).

package_bib(Dir, Copy) :-
    session_bib(Bib),
    exists_file(Bib),
    !,
    file_base_name(Bib, Name),
    directory_file_path(Dir, Name, Copy),
    copy_file(Bib, Copy).
package_bib(_, none).

package_preamble(Project, Copy) :-
    Project \== none,
    project_preamble(Project, Pre),
    exists_file(Pre),
    !,
    project_preamble(Copy, New),
    copy_file(Pre, New).
package_preamble(_, _).                     % export_tex makes a new one

%   Classes and styles next to the project, such as those of a journal

copy_styles(none, _) :- !.
copy_styles(Home, Dir) :-
    directory_files(Home, Names),
    forall(( member(Name, Names),
             file_name_extension(_, Ext, Name),
             memberchk(Ext, [cls, sty, bst]) ),
           ( directory_file_path(Home, Name, Source),
             copy_in(Source, Dir, Name) )).

copy_in(Source, Dir, Target) :-
    directory_file_path(Dir, Target, Copy),
    file_directory_name(Copy, Folder),
    make_directory_path(Folder),
    copy_file(Source, Copy).

%   Found is a list of file(Source, Target), each file once, and missing(Path)

%   Rewritten has the passages of the AI in the new text: also the files of the
%   text that they would replace are needed, since the .tex still has it.

node_files(Home, node(I, K, T, S0, X, Y), node(I, K, T, S, X, Y), Rewritten, F0, F) :-
    new_paths(Home, S0, S, F0, F1),
    (   session_passages(I, Passages)
    ->  pieces(Passages, 0, S0, Pieces0),
        old_text(Pieces0, Old0),
        new_paths(Home, Old0, Old, F1, F),
        maplist(piece_paths(Home, F), Pieces0, Pieces1),
        (   new_text(Pieces1, S), old_text(Pieces1, Old)
        ->  Pieces = Pieces1
        ;   Pieces = [S-Old]                % a passage starts or ends inside a path
        ),
        rewritten_pieces(Pieces, I, 0, Rewritten)
    ;   Rewritten = [], F = F1
    ).

%   The text as a list of New-Old: what was not rewritten is the same in both

pieces([], From, Text, [S-S]) :-
    sub_string(Text, From, _, 0, S).
pieces([passage(B, New, Old)|Ps], From, Text, [S-S, New-Old|Pieces]) :-
    N is B-From,
    sub_string(Text, From, N, _, S),
    string_length(New, L),
    E is B+L,
    pieces(Ps, E, Text, Pieces).

new_text(Pieces, Text) :- pairs_keys(Pieces, Ss), atomics_to_string(Ss, Text).
old_text(Pieces, Text) :- pairs_values(Pieces, Ss), atomics_to_string(Ss, Text).

piece_paths(Home, F, New0-Old0, New-Old) :-
    new_paths(Home, New0, New, F, _),
    new_paths(Home, Old0, Old, F, _).

rewritten_pieces([], _, _, []).
rewritten_pieces([New-Old|Ps], I, B, Rs) :-
    (   New == Old -> Rs = Rs1 ; Rs = [rewritten(I, B, New, Old)|Rs1] ),
    string_length(New, L),
    E is B+L,
    rewritten_pieces(Ps, I, E, Rs1).

new_paths(Home, Text0, Text, F0, F) :-
    text_files(Text0, Home, Parts, F0, F),
    atomics_to_string(Parts, Text).

text_files(Text, Home, Parts, F0, F) :-
    (   next_file(Text, Before, Command, Path, After)
    ->  include_file(Home, Command, Path, NewPath, F0, F1),
        Parts = [Before, NewPath|Parts1],
        text_files(After, Home, Parts1, F1, F)
    ;   Parts = [Text], F = F0
    ).

%   Before ends with the "{" of the first command that has a file

next_file(Text, Before, Command, Path, After) :-
    findall(B-C, ( file_command(C, _), command_at(Text, C, B) ), Places0),
    keysort(Places0, [B0-Command|_]),
    string_length(Command, L),
    B1 is B0+L,
    sub_string(Text, B1, _, 0, Rest),
    (   sub_string(Rest, O, 1, _, "{"),
        sub_string(Rest, C1, 1, A, "}"), C1 > O
    ->  true
    ),
    E is B1+O+1,
    sub_string(Text, 0, E, _, Before),
    From is O+1, N is C1-From,
    sub_string(Rest, From, N, _, Path),
    A1 is A+1,
    sub_string(Rest, _, A1, 0, After).

%   The first \input that is not the start of another command

command_at(Text, Command, B) :-
    sub_string(Text, B, _, A, Command),
    (   A =:= 0
    ->  true
    ;   sub_string(Text, _, A, 0, Rest),
        sub_string(Rest, 0, 1, _, Next),
        \+ char_type(Next, alpha)
    ),
    !.

include_file(Home, Command, Path, NewPath, F0, F) :-
    normalize_space(atom(File0), Path),
    (   existing(Home, Command, File0, Source)
    ->  (   memberchk(file(Source, Target), F0)
        ->  F = F0
        ;   target(Home, Source, F0, Target),
            F = [file(Source, Target)|F0]
        ),
        (   \+ is_absolute_file_name(File0), \+ sub_atom(Target, 0, _, _, 'files/')
        ->  NewPath = Path
        ;   NewPath = Target
        )
    ;   NewPath = Path,
        F = [missing(File0)|F0]
    ).

existing(Home, Command, File0, Source) :-
    \+ sub_atom(File0, _, _, _, \),         % a macro in the name
    (   is_absolute_file_name(File0)
    ->  File = File0
    ;   Home \== none,
        directory_file_path(Home, File0, File)
    ),
    file_command(Command, Exts),
    member(Ext, [''|Exts]),
    atom_concat(File, Ext, Source0),
    exists_file(Source0),
    !,
    absolute_file_name(Source0, Source).

%   A file inside the folder of the project keeps its place

target(Home, Source, _, Target) :-
    Home \== none,
    stored_inside(Home, Source, Target),
    !.
target(_, Source, Found, Target) :-
    file_base_name(Source, Name),
    file_name_extension(Base, Ext, Name),
    between(1, inf, I),
    (   I =:= 1 -> Name1 = Name
    ;   format(atom(Base1), '~w-~d', [Base, I]),
        file_name_extension(Base1, Ext, Name1)
    ),
    atom_concat('files/', Name1, Target),
    downcase_atom(Target, Lower),
    \+ ( member(file(_, Other), Found), downcase_atom(Other, Lower) ),
    !.

stored_inside(Home, Source, Target) :-
    directory_file_path(Home, project, Project),
    stored_path(Project, Source, Target),
    \+ is_absolute_file_name(Target).

files_in(Dir, Prefix, Names) :-
    directory_files(Dir, Entries0),
    msort(Entries0, Entries),
    findall(Name,
            ( member(E, Entries), E \== '.', E \== '..',
              directory_file_path(Dir, E, Path),
              atom_concat(Prefix, E, Name0),
              (   exists_directory(Path)
              ->  atom_concat(Name0, /, Prefix1),
                  files_in(Path, Prefix1, Inside),
                  member(Name, Inside)
              ;   Name = Name0
              ) ),
            Names).

%   A package that is there already is replaced only when the new one is ready

zip_files(Zip, Dir, Names) :-
    atom_concat(Zip, '.tmp', Tmp),
    catch(( setup_call_cleanup(zip_open(Tmp, write, Z, []),
                               maplist(zip_file(Z, Dir), Names),
                               zip_close(Z)),
            ( exists_file(Zip) -> delete_file(Zip) ; true ),
            rename_file(Tmp, Zip) ),
          Error,
          ( catch(delete_file(Tmp), _, true), throw(Error) )).

zip_file(Z, Dir, Name) :-
    directory_file_path(Dir, Name, File),
    time_file(File, Time),
    setup_call_cleanup(
        open(File, read, In, [type(binary)]),
        setup_call_cleanup(
            zipper_open_new_file_in_zip(Z, Name, Out, [time(Time)]),
            ( set_stream(Out, type(binary)), copy_stream_data(In, Out) ),
            close(Out)),
        close(In)).
