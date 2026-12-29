/*  LogicalCompose: the projects opened or saved last, the newest first.

    One path for each line, in recent-files.txt next to the program. The list
    is a convenience: if it cannot be read or written, there is just no list.
*/
:- module(lc_recent,
          [ recent_files/1,         % -Files
            add_recent/1,           % +File
            forget_recent/1         % +File
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(readutil)).
:- use_module(lc_config).
:- use_module(lc_latex).

:- dynamic recent_list/1.

:- use_module(lc_paths).
:- program_dir(Dir),
   atom_concat(Dir, '/recent-files.txt', File),
   retractall(recent_list(_)),
   assertz(recent_list(File)).

recent_files(Files) :-
    recent_list(List),
    exists_file(List),
    catch(read_file_to_string(List, S, [encoding(utf8)]), _, fail),
    !,
    split_string(S, "\n", "\r ", Lines),
    findall(F, ( member(L, Lines), L \== "", atom_string(F, L) ), Files).
recent_files([]).

add_recent(File0) :-
    absolute_file_name(File0, File),
    other_files(File, Files),
    config(files, recent, Max),
    findall(F, ( nth1(I, [File|Files], F), I =< Max ), Kept),
    write_list(Kept).

forget_recent(File) :-
    other_files(File, Files),
    write_list(Files).

%   On Windows the same file may be written with other capitals

other_files(File, Files) :-
    recent_files(Files0),
    exclude(same(File), Files0, Files).

same(A, B) :-
    (   A == B
    ->  true
    ;   current_prolog_flag(windows, true),
        downcase_atom(A, L), downcase_atom(B, L)
    ).

write_list(Files) :-
    recent_list(List),
    atomic_list_concat(Files, '\n', S),
    catch(write_file(List, S), _, true).
