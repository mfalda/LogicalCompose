/*  LogicalCompose: settings from logicalcompose.ini, next to the program.

    The file belongs to the user: the program reads it when it starts, and
    config_write/3 changes one line of it when the user asks for it. Anything missing or wrong takes the default below, and
    wrong lines are listed by config_problems/1.

    There is no .ini reader in the SWI-Prolog library, and an ordinary one
    would not do: here "\" and "%" are LaTeX and must stay as they are.
*/
:- module(lc_config,
          [ config/3,               % +Section, +Name, -Value
            latex_commands/1,       % -Commands
            arrow_labels/1,         % -Pairs
            arrow_inverses/1,       % -Pairs
            templates/1,            % -Pairs
            config_problems/1,      % -Strings
            config_read/1,          % +File
            config_write/3          % +Section, +Name, +Value
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(readutil)).
:- use_module(library(filesex)).
:- use_module(library(uri)).

%   parameter(Section, Name, Type, Default)

parameter(article,   language,         word,        italian).
parameter(article,   'citation style', word,        plain).
parameter(article,   'float position', word,        htbp).
parameter(colours,   abstract,         colour,      '#e4d8f5').
parameter(colours,   section,          colour,      '#ffd98a').
parameter(colours,   subsection,       colour,      '#fff0c9').
parameter(colours,   text,             colour,      '#ffffff').
parameter(colours,   figure,           colour,      '#cfe8cf').
parameter(colours,   table,            colour,      '#cfe2f5').
parameter(colours,   equation,         colour,      '#e6e2d3').
parameter(colours,   transition,       colour,      '#f4c4f4').
parameter(colours,   warning,          colour,      '#ffe3c2').
parameter(colours,   error,            colour,      '#ffd6d6').
parameter(colours,   'transition border', colour,   '#c030c0').
parameter(colours,   'warning border', colour,      '#d97000').
parameter(colours,   'error border',   colour,      '#d02020').
parameter(syntax,    command,          colour,      '#0b5cad').
parameter(syntax,    brace,            colour,      '#a0440a').
parameter(syntax,    formula,          colour,      '#1f7a33').
parameter(syntax,    comment,          colour,      '#7d7d7d').
parameter(syntax,    link,             colour,      '#0a8f6a').
parameter(labels,    section,          word,        sec).
parameter(labels,    figure,           word,        fig).
parameter(labels,    table,            word,        tbl).
parameter(labels,    equation,         word,        eq).
parameter(files,     recent,           integer(0, 30), 10).
parameter(code,      r,                line,        '').
parameter(code,      python,           line,        '').
parameter(code,      timeout,          integer(1, 3600), 60).
parameter(pdf,       viewer,           word,        window).
parameter(pdf,       zoom,             integer(30, 300), 100).
parameter(figures,   width,            integer(5, 100), 80).
parameter(colours,   proposal,         colour,      '#d4d4d4').
parameter(colours,   linked,           colour,      '#0a8f6a').
parameter(colours,   dotted,           colour,      '#1a5cff').
parameter(texts,     font,             line,        helvetica).
parameter(nodes,     shadow,           integer(0, 10), 2).
parameter(problems,  lines,            integer(2, 20), 5).
parameter(problems,  overfull,         integer(0, 1000), 1).
parameter(ai,        address,          url,         'http://127.0.0.1:11434').
parameter(ai,        model,            line,        none).
parameter(ai,        context,          integer(1024, 1000000), 8192).
parameter(ai,        timeout,          integer(5, 3600), 300).
parameter(ai,        thinking,         word,        no).
parameter(ai,        role,             line,
    'You help the author of a scientific article. Be concrete and brief.').
parameter(ai,        unblock,          line,
    'Ask three questions that help the author to write the idea in question, and give two openings of sentences with [...] to fill in. No facts.').
parameter(ai,        points,           line,
    'Suggest from three to five points that the idea in question should discuss.').
parameter(ai,        critique,         line,
    'List the strongest counterarguments to the idea in question, and the weaknesses of its logic.').
parameter(ai,        rewrite,          line,
    'Rewrite the passage so that it is clearer, with the same meaning. Answer with the new passage only, in LaTeX.').
parameter(ai,        smooth,           line,
    'Rewrite the passage, the first sentence of the idea, so that it follows from what the reader has just read. Answer with the new sentence only, in LaTeX.').
parameter(ai,        evidence,         line,
    'Which of these abstracts support what the idea in question claims? Quote a sentence of each, word for word.').
parameter(ai, citations, line,
    'Check whether each cited source supports what the idea claims of it. Verdict: supported, unsure or contradicted. Quote both the claim and the source word for word.').
parameter(ai, matrix, line,
    'Compare every row and cell of this table with the ideas of the article and the cited sources. List only cells that contradict them or have no support there, quoting both word for word.').
parameter(ai,        why,              line,
    'Is this arrow right? Verdict: clear, none or reverse. Reason: one plain sentence.').
parameter(ai,        abstract,         line,
    'Write the abstract of this article, in one paragraph and in its language, with only what the article says. Answer with the paragraph only, in LaTeX.').
parameter(ai,        conclusions,      line,
    'Write the conclusions of this article, in its language, with only what the article says. The first line is the heading. Answer in LaTeX.').
parameter(ai,        gaps,             line,
    'Read the ideas in order, as a new reader. List what is used before it is explained, what is never taken up again, and what is missing. Quote the words each finding is about.').
parameter(ai,        message,          line,
    'In one sentence, which claim does a reader get from this article, and in which respect? Is it in the introduction? Which ideas do not serve it?').
parameter(turtle,    namespace,        iri,         'http://example.org/article#').
parameter(scrolling, speed,            integer(1, 20), 2).

%   Used only if the file has no commands at all
default_command("\\textbf{<>}", "bold").
default_command("\\emph{<>}",   "emphasis").
default_command("\\cite{<>}",   "citation").
default_command("\\ref{<>}",    "reference to a label").

:- dynamic
    value/3,                        % Section, Name, Value
    command/2,                      % Template, Description
    label/3,                        % Label of an arrow, Inverse or "", Style
    template/2,                     % Name, \documentclass line
    problem/1,
    loaded/0,
    ini_file/1.

:- use_module(lc_paths).
:- program_dir(Dir),
   directory_file_path(Dir, 'logicalcompose.ini', File),
   retractall(ini_file(_)),
   assertz(ini_file(File)).

ensure_loaded_config :-
    loaded,
    !.
ensure_loaded_config :-
    ini_file(File),
    config_read(File).

%!  config(+Section, +Name, -Value)

config(Section, Name, Value) :-
    ensure_loaded_config,
    (   value(Section, Name, Value0)
    ->  Value = Value0
    ;   parameter(Section, Name, _, Value)
    ).

%!  latex_commands(-Commands)
%   List of command(Template, Description), in the order of the file

latex_commands(Commands) :-
    ensure_loaded_config,
    findall(command(T, D), command(T, D), Cs),
    (   Cs == []
    ->  findall(command(T, D), default_command(T, D), Commands)
    ;   Commands = Cs
    ).

%!  arrow_labels(-Pairs)
%   Pairs Label-Style, in the order of the file. Style is solid or dotted.

arrow_labels(Pairs) :-
    ensure_loaded_config,
    findall(L-S, label(L, _, S), Pairs).

%!  arrow_inverses(-Pairs)
%   Pairs Label-Inverse of the labels that have one: how the arrow reads from
%   the idea it goes to

arrow_inverses(Pairs) :-
    ensure_loaded_config,
    findall(L-I, ( label(L, I, _), I \== "" ), Pairs).

%!  templates(-Pairs)
%   Pairs Name-ClassLine, both strings, in the order of the file

templates(Pairs) :-
    ensure_loaded_config,
    findall(N-L, template(N, L), Pairs).

config_problems(Problems) :-
    ensure_loaded_config,
    findall(P, problem(P), Problems).

%!  config_read(+File)

config_read(File) :-
    retractall(value(_, _, _)),
    retractall(command(_, _)),
    retractall(label(_, _, _)),
    retractall(template(_, _)),
    retractall(problem(_)),
    (   loaded -> true ; assertz(loaded) ),
    catch(read_lines(File, Lines), E, true),
    (   nonvar(E)
    ->  assertz(problem("file not found or not readable; using the defaults"))
    ;   read_section(Lines, 1, none)
    ).

read_lines(File, Lines) :-
    setup_call_cleanup(open(File, read, In, [encoding(utf8), bom(true)]),
                       read_string(In, _, S),
                       close(In)),
    split_string(S, "\n", "\r", Lines).

read_section([], _, _).
read_section([L0|Ls], N, Section0) :-
    split_string(L0, "", " \t", [L]),
    (   ( L == "" ; sub_string(L, 0, 1, _, C), memberchk(C, [";", "#"]) )
    ->  Section = Section0
    ;   string_concat("[", R, L), string_concat(Name, "]", R)
    ->  string_lower(Name, Lower),
        section(Lower, N, Section)
    ;   Section = Section0,
        entry(Section, L, N)
    ),
    N1 is N+1,
    read_section(Ls, N1, Section).

section(Name, _, commands) :-
    split_string(Name, ":", " ", ["commands"|_]),
    !.
section("arrows", _, arrows) :- !.
section("templates", _, templates) :- !.
section(Name, _, Section) :-
    atom_string(Section, Name),
    known_section(Section),
    !.
section(Name, N, unknown) :-
    wrong(N, "unknown section [~w]", [Name]).

known_section(Section) :-
    parameter(Section, _, _, _),
    !.

entry(unknown, _, _) :- !.
entry(Section, L, N) :-
    (   once(sub_string(L, B, 3, A, " = "))     % LaTeX may contain "="
    ->  sub_string(L, 0, B, _, Name0),
        sub_string(L, _, A, 0, Value0),
        split_string(Name0, "", " \t", [Name]),
        split_string(Value0, "", " \t", [Value]),
        store(Section, Name, Value, N)
    ;   wrong(N, "not of the form: name = value", [])
    ).

store(commands, Template, Description, N) :-
    !,
    (   sub_string(Template, 0, 1, _, "\\")
    ->  assertz(command(Template, Description))
    ;   wrong(N, "a command must start with \\", [])
    ).
store(arrows, Labels, Style0, N) :-
    !,
    (   once(sub_string(Labels, B, 3, A, " / "))
    ->  sub_string(Labels, 0, B, _, Label0),
        sub_string(Labels, _, A, 0, Inverse0),
        split_string(Label0, "", " \t", [Label]),
        split_string(Inverse0, "", " \t", [Inverse])
    ;   Label = Labels, Inverse = ""
    ),
    (   string_lower(Style0, Style1), atom_string(Style, Style1),
        memberchk(Style, [solid, dotted]),
        Label \== ""
    ->  assertz(label(Label, Inverse, Style))
    ;   wrong(N, "after an arrow label, write solid or dotted", [])
    ).
store(templates, Name, Line, N) :-
    !,
    (   string_concat("\\documentclass", _, Line)
    ->  assertz(template(Name, Line))
    ;   wrong(N, "a template must be a \\documentclass line", [])
    ).
store(Section, Name0, String, N) :-
    string_lower(Name0, Name1),
    atom_string(Name, Name1),
    (   parameter(Section, Name, Type, _)
    ->  (   typed(Type, String, Value)
        ->  retractall(value(Section, Name, _)),
            assertz(value(Section, Name, Value))
        ;   wrong(N, "wrong value for ~w: ~w", [Name, String])
        )
    ;   wrong(N, "unknown setting ~w", [Name])
    ).

typed(word, S, A) :-
    S \== "",
    string_codes(S, Cs),
    forall(member(C, Cs), ( code_type(C, alnum) ; memberchk(C, `-_`) )),
    atom_string(A, S).
typed(colour, S, A) :-
    string_codes(S, [0'#|Cs]),
    length(Cs, 6),
    forall(member(C, Cs), code_type(C, xdigit(_))),
    atom_string(A, S).
typed(line, S, A) :-
    S \== "",
    atom_string(A, S).
typed(url, S, A) :-
    atom_string(A, S),
    uri_components(A, uri_components(Scheme, Host, _, _, _)),
    memberchk(Scheme, [http, https]),
    atom(Host),
    !.
typed(iri, S, A) :-
    atom_string(A, S),
    uri_is_global(A),
    ( sub_atom(A, _, 1, 0, '#') ; sub_atom(A, _, 1, 0, '/') ),
    \+ ( sub_atom(A, _, 1, _, C), memberchk(C, [' ', '<', '>', '"']) ),
    !.
typed(integer(Low, High), S, I) :-
    catch(number_string(I, S), _, fail),
    integer(I),
    between(Low, High, I).

%!  config_write(+Section, +Name, +Value)
%   Replace the line of this setting, or add it at the top of its section, and
%   leave all the rest of the file as it is.

config_write(Section, Name, Value) :-
    ensure_loaded_config,
    ini_file(File),
    setup_call_cleanup(open(File, read, In, [encoding(utf8), newline(posix), bom(false)]),
                       read_string(In, _, S0),
                       close(In)),
    split_string(S0, "\n", "", Lines0),        % a "\r" stays at the end of a line
    (   Lines0 = [L|_], string_concat(_, "\r", L) -> CR = "\r" ; CR = "" ),
    format(string(Line), "~w = ~w~w", [Name, Value, CR]),
    format(string(Header), "[~w]", [Section]),
    (   append(Before, [H|Rest0], Lines0),
        split_string(H, "", " \t\r", [H1]), string_lower(H1, Header)
    ->  (   append(Same, [Old|Rest], Rest0),
            \+ ( member(X, Same), string_concat("[", _, X) ),
            setting_line(Old, Name)
        ->  append([Before, [H|Same], [Line|Rest]], Lines)
        ;   append(Before, [H, Line|Rest0], Lines)
        )
    ;   string_concat(Header, CR, H2),
        append(Lines0, [H2, Line, ""], Lines)
    ),
    atomic_list_concat(Lines, '\n', S),
    atom_concat(File, '.tmp', Tmp),
    setup_call_cleanup(open(Tmp, write, Out, [encoding(utf8), newline(posix), bom(false)]),
                       write(Out, S),
                       close(Out)),
    rename_file(Tmp, File),
    retractall(value(Section, Name, _)),
    assertz(value(Section, Name, Value)).

setting_line(Line, Name) :-
    once(sub_string(Line, B, 3, _, " = ")),
    sub_string(Line, 0, B, _, Name0),
    split_string(Name0, "", " \t", [Name1]),
    string_lower(Name1, Name2),
    atom_string(Name, Name2).

wrong(N, Format, Args) :-
    format(string(S0), Format, Args),
    format(string(S), "line ~d: ~s", [N, S0]),
    assertz(problem(S)).
