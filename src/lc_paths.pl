/*  LogicalCompose: where the program is. The modules are in src, the settings,
    icons and blueprints in the folder above it.
*/
:- module(lc_paths,
          [ program_dir/1,          % -Folder
            program_file/2          % +Relative, -Path
          ]).

:- dynamic root/1.

:- prolog_load_context(directory, Src),
   file_directory_name(Src, Root),
   retractall(root(_)),
   assertz(root(Root)).

program_dir(Root) :- root(Root).

program_file(Relative, Path) :-
    root(Root),
    directory_file_path(Root, Relative, Path).
