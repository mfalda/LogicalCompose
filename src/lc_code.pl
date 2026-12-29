/*  LogicalCompose: variables computed by a piece of R or Python code.

    Such a variable is variable(Name, 0, Value), as any other, together with
    code(Name, Language, Code, Stamp). Value is the last result. The list of the
    codes is in the order in which they run: those of one language run in one
    session, so that each sees what the ones above it define. Stamp tells
    whether the result is that of the code as it is now: it is computed from the
    code and from all those above it in the same language, and it is "" before
    the first run.

    A project can come from somebody else, and its code can do anything: it
    runs only after the author has allowed it. What was allowed is kept next to
    the program, not in the project. This module does not depend on XPCE.
*/
:- module(lc_code,
          [ code_language/2,        % ?Language, ?Label
            code_stamps/2,          % +Codes, -Stamps
            stale_codes/2,          % +Codes, -Names
            run_codes/3,            % +Codes, +Folder, -Results
            code_allowed/2,         % +File, +Codes
            allow_code/2            % +File, +Codes
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(process)).
:- use_module(library(sha)).
:- use_module(library(filesex)).
:- use_module(library(readutil)).
:- use_module(lc_config).
:- use_module(lc_latex).

:- dynamic consent_file/1.

:- use_module(lc_paths).
:- program_dir(Dir),
   atom_concat(Dir, '/code-allowed.txt', File),
   retractall(consent_file(_)),
   assertz(consent_file(File)).

code_language(r, 'R').
code_language(python, 'Python').

hash(Term, Hash) :-
    format(string(S), "~q", [Term]),
    sha_hash(S, Bytes, [algorithm(sha256), encoding(utf8)]),
    hex_bytes(Atom, Bytes),
    atom_string(Atom, Hash).

%!  code_stamps(+Codes, -Stamps)
%   Stamps are Name-Stamp, as they are after a run of Codes as they are now

code_stamps(Codes, Stamps) :-
    stamps(Codes, [], Stamps).

stamps([], _, []).
stamps([code(Name, L, Code, _)|Codes], Above, [Name-Stamp|Stamps]) :-
    Now = [L-Code|Above],
    include(of_language(L), Now, Same),
    hash(Same, Stamp),
    stamps(Codes, Now, Stamps).

of_language(L, L-_).

stale_codes(Codes, Names) :-
    code_stamps(Codes, Stamps),
    findall(Name,
            ( member(code(Name, _, _, Stamp), Codes),
              \+ memberchk(Name-Stamp, Stamps) ),
            Names).


                /*******************************
                *            CONSENT           *
                *******************************/

%   One line for each version of the code that was allowed: the hash of its code
%   and the path of the project, the newest first. The code is the same as
%   allowed also when its variables have other values. A project not yet saved
%   is allowed only until the program is closed.

:- dynamic allowed_now/1.

code_allowed(_, []) :- !.
code_allowed(none, Codes) :-
    !,
    code_hash(Codes, Hash),
    allowed_now(Hash).
code_allowed(File, Codes) :-
    code_line(File, Codes, Line),
    consent_lines(Lines),
    memberchk(Line, Lines).

allow_code(_, []) :- !.
allow_code(none, Codes) :-
    !,
    code_hash(Codes, Hash),
    ( allowed_now(Hash) -> true ; assertz(allowed_now(Hash)) ).
allow_code(File, Codes) :-
    code_line(File, Codes, Line),
    consent_lines(Lines0),
    (   Lines0 = [Line|_]
    ->  true
    ;   delete(Lines0, Line, Lines1),
        consent_file(List),
        findall(S, ( nth1(I, [Line|Lines1], P-H), I =< 200,
                     format(string(S), "~w ~w~n", [H, P]) ), Ss),
        atomics_to_string(Ss, Text),
        catch(write_file(List, Text), _, true)
    ).

code_line(File0, Codes, Path-Hash) :-
    absolute_file_name(File0, File),
    atom_string(File, Path),
    code_hash(Codes, Hash).

code_hash(Codes, Hash) :-
    maplist([code(_, L, C, _), L-C]>>true, Codes, Pairs),
    hash(Pairs, Hash).

consent_lines(Lines) :-
    consent_file(List),
    exists_file(List),
    catch(read_file_to_string(List, S, [encoding(utf8)]), _, fail),
    !,
    split_string(S, "\n", "\r", Ss),
    findall(Path-Hash,
            ( member(L, Ss), sub_string(L, 64, 1, After, " "),
              sub_string(L, 0, 64, _, Hash), sub_string(L, _, After, 0, Path) ),
            Lines).
consent_lines([]).


                /*******************************
                *             RUNS             *
                *******************************/

%!  run_codes(+Codes, +Folder, -Results)
%
%   Run all the codes, those of each language in one new session, with Folder as
%   current folder. Results are Name-ok(Value) or Name-error(Message), in the
%   order of Codes.

run_codes(Codes, Folder, Results) :-
    findall(L, code_language(L, _), Languages),
    maplist(run_language(Codes, Folder), Languages, Lists),
    append(Lists, Pairs),
    maplist({Pairs}/[code(Name, _, _, _), Name-R]>>memberchk(Name-R, Pairs), Codes, Results).

run_language(Codes, Folder, Language, Results) :-
    findall(Name-Code, member(code(Name, Language, Code, _), Codes), Boxes),
    (   Boxes == []
    ->  Results = []
    ;   tmp_file(lc_code, Dir),
        make_directory(Dir),
        call_cleanup(run_boxes(Language, Boxes, Folder, Dir, Results),
                     catch(delete_directory_and_contents(Dir), _, true))
    ).

run_boxes(Language, Boxes, Folder, Dir, Results) :-
    forall(nth0(I, Boxes, _-Code), box_file(Dir, code, I, File, write_file(File, Code))),
    driver(Language, Name, Source),
    directory_file_path(Dir, Name, Driver),
    write_file(Driver, Source),
    length(Boxes, N),
    catch(run(Language, Driver, Dir, N, Folder, Status), Error, true),
    (   nonvar(Error) -> message_to_codes(Error, Language, Why)
    ;   Status == timeout
    ->  config(code, timeout, T), format(string(Why), "stopped after ~w seconds", [T])
    ;   format(string(Why), "~w did not run it (~w)", [Language, Status])
    ),
    findall(Box-Result,
            ( nth0(I, Boxes, Box-_), box_result(Dir, I, Why, Result) ),
            Results).

box_file(Dir, Kind, I, File, Goal) :-
    format(atom(Name), '~w_~d', [Kind, I]),
    directory_file_path(Dir, Name, File),
    call(Goal).

box_result(Dir, I, Why, Result) :-
    (   box_file(Dir, ok, I, File, exists_file(File))
    ->  read_file_to_string(File, S0, [encoding(utf8)]),
        split_string(S0, "", " \t\r\n", [S]),
        Result = ok(S)
    ;   box_file(Dir, err, I, File, exists_file(File))
    ->  read_file_to_string(File, S, [encoding(utf8)]),
        Result = error(S)
    ;   Result = error(Why)
    ).

message_to_codes(error(existence_error(_, _), _), Language, Why) :-
    !,
    format(string(Why), "~w was not found: see [code] in logicalcompose.ini", [Language]).
message_to_codes(Error, _, Why) :-
    message_to_text(Error, Why).

message_to_text(Error, Text) :-
    format(string(Text), "~q", [Error]).

run(Language, Driver, Dir, N, Folder, Status) :-
    program(Language, Program),
    process_create(Program, [file(Driver), file(Dir), N],
                   [ cwd(Folder), stdin(null), stdout(null), stderr(null),
                     process(PID), window(false) ]),
    config(code, timeout, Seconds),
    get_time(Now),
    wait(PID, Now+Seconds, Status).

wait(PID, End, Status) :-
    process_wait(PID, S, [timeout(0)]),
    (   S \== timeout
    ->  Status = S
    ;   get_time(T), T > End
    ->  process_kill(PID),
        process_wait(PID, _),
        Status = timeout
    ;   sleep(0.05),
        wait(PID, End, Status)
    ).

%   The program named in the .ini, if it is there; otherwise the one in the PATH

program(Language, Program) :-
    config(code, Language, Set),
    ( Set \== '', expand_file_name(Set, [File|_]), exists_file(File)
    -> Program = File
    ; default_program(Language, Name),
        Program = path(Name)
    ).

default_program(r, 'Rscript').
default_program(python, python).

%   A result is a number, written so that LaTeX can calculate with it, or a
%   text; several values are separated by commas

driver(python, 'driver.py', "\c
import ast, math, sys
folder, count = sys.argv[1], int(sys.argv[2])
space = {'__name__': '__main__'}

def show(v):
    if hasattr(v, 'tolist'):
        v = v.tolist()
    if isinstance(v, str):
        return v
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        if not math.isfinite(v):
            raise ValueError('not a finite number')
        return format(v, '.12g')
    if isinstance(v, (list, tuple)) and v:
        return ', '.join(show(x) for x in v)
    if v is None or isinstance(v, (list, tuple)):
        raise ValueError('the last line gives no value')
    return str(v)

for i in range(count):
    try:
        with open(f'{folder}/code_{i}', encoding='utf-8-sig') as f:
            tree = ast.parse(f.read())
        if not tree.body:
            raise ValueError('there is no code')
        last = tree.body[-1]
        if isinstance(last, ast.Expr):
            tree.body.pop()
            value = last.value
        elif isinstance(last, ast.Assign) and isinstance(last.targets[0], ast.Name):
            value = ast.Name(last.targets[0].id, ast.Load())
        else:
            raise ValueError('the last line is not a value')
        exec(compile(tree, '<code>', 'exec'), space)
        expression = ast.fix_missing_locations(ast.Expression(value))
        kind, out = 'ok', show(eval(compile(expression, '<code>', 'eval'), space))
    except BaseException as e:
        kind, out = 'err', f'{type(e).__name__}: {e}'
    with open(f'{folder}/{kind}_{i}', 'w', encoding='utf-8', errors='replace') as f:
        f.write(out)
").
driver(r, 'driver.R', "\c
args <- commandArgs(TRUE)
folder <- args[1]
space <- new.env(parent = globalenv())
show <- function(v) {
  if (is.null(v) || length(v) == 0) stop('the last line gives no value')
  if (is.numeric(v)) {
    if (any(!is.finite(v))) stop('not a finite number')
    v <- vapply(v, function(x) format(x, digits = 12, scientific = FALSE, trim = TRUE, decimal.mark = '.', big.mark = ''), '')
  } else if (!is.atomic(v) && !is.factor(v)) stop('the last value is not a number or a text')
  paste(as.character(v), collapse = ', ')
}
for (i in seq_len(as.integer(args[2])) - 1) {
  r <- tryCatch({
    code <- parse(file.path(folder, paste0('code_', i)), encoding = 'UTF-8')
    list('ok', show(eval(code, space)))
  }, error = function(e) list('err', conditionMessage(e)))
  con <- file(file.path(folder, paste0(r[[1]], '_', i)), open = 'wb')
  writeLines(enc2utf8(r[[2]]), con, useBytes = TRUE)
  close(con)
}
").
