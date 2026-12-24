/*  LogicalCompose: the LaTeX of a figure from an image file, and of a table
    from its cells. No graphics here: the windows are in logicalcompose.pl.
*/
:- module(lc_insert,
          [ image_extensions/1,     % -Atom, as "png;jpg"
            image_text/4,           % +File, +Project, +Text0, -Result
            image_title/2,          % +File, -Title
            cell_tex/2,             % +PlainText, -LaTeX
            table_text/4            % +Cells, +Rows, +Columns, -Text
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(clpfd), [transpose/2]).
:- use_module(lc_config).
:- use_module(lc_session).

%   What pdflatex can include

image_extensions('png;jpg;jpeg;pdf').

%!  image_text(+File, +Project, +Text0, -Result)
%
%   Result is text(Text), the contents of a figure with File, or
%   problem(Message). Project is the .lcp file, or none. Text0 is the
%   present text of the figure: if it already has an image, only the name
%   of the file changes. Fails if Text0 is something else.

image_text(File, _, _, problem(Message)) :-
    file_name_extension(_, Ext0, File),
    downcase_atom(Ext0, Ext),
    image_extensions(All),
    atomic_list_concat(Exts, ;, All),
    \+ memberchk(Ext, Exts),
    !,
    atomic_list_concat(Exts, ', ', Names),
    format(string(Message),
           "LaTeX cannot read this image: convert it to one of ~w", [Names]).
image_text(File, Project, Text0, Result) :-
    ( Project == none -> Path = File ; stored_path(Project, File, Path) ),
    (   member(C, ['%', '#', '{', '}', '~', '\\', '$', '^', '"']),
        sub_atom(Path, _, _, _, C)
    ->  format(string(Message),
               "LaTeX cannot read a file with ~w in its name or folder: rename it", [C]),
        Result = problem(Message)
    ;   with_image(Text0, Path, Text),
        Result = text(Text)
    ).

with_image(Text0, Path, Text) :-
    split_string(Text0, "", " \t\n", [""]),
    !,
    config(figures, width, Percent),
    Width is Percent/100.0,
    format(string(Text), "\\includegraphics[width=~w\\linewidth]{~w}", [Width, Path]).
with_image(Text0, Path, Text) :-
    sub_string(Text0, B, L, _, "\\includegraphics"),
    B1 is B+L,
    sub_string(Text0, B1, _, 0, Rest),
    once(sub_string(Rest, O, 1, _, "{")),
    once(( sub_string(Rest, C, 1, A, "}"), C > O )),
    !,
    End is B1+O+1,
    sub_string(Text0, 0, End, _, Before),
    A1 is A+1,
    sub_string(Rest, _, A1, 0, After),
    atomics_to_string([Before, Path, After], Text).

%!  image_title(+File, -Title)
%   A first caption, from the name of the file

image_title(File, Title) :-
    file_base_name(File, Base),
    file_name_extension(Name, _, Base),
    split_string(Name, "-_ ", "-_ ", Words0),
    exclude(==(""), Words0, Words),
    (   Words == []
    ->  Title = "New figure"
    ;   atomics_to_string(Words, ' ', Title0),
        sub_string(Title0, 0, 1, _, First), sub_string(Title0, 1, _, 0, Rest),
        string_upper(First, Capital),
        string_concat(Capital, Rest, Title)
    ).

atomics_to_string(Parts, Separator, String) :-
    atomic_list_concat(Parts, Separator, Atom),
    atom_string(Atom, String).

%!  table_text(+Cells, +Rows, +Columns, -Text)
%
%   Cells has a line for each row; the cells are separated by Tabs, as when
%   copied from a spreadsheet, or else by "|". If it is empty, the table has
%   Rows rows and Columns columns of empty cells. The first row is the
%   heading. A column of numbers goes to the right.

table_text(Cells, Rows0, Columns0, Text) :-
    cells(Cells, Table0),
    (   Table0 == []
    ->  length(Table, Rows0),
        maplist(empty_row(Columns0), Table)
    ;   pad(Table0, Table)
    ),
    Table = [Heading|Body],
    (   Body == []
    ->  findall(l, member(_, Heading), Aligns)
    ;   transpose(Body, Columns),
        maplist(column_align, Columns, Aligns)
    ),
    atomic_list_concat(Aligns, Spec),
    row_tex(Heading, HeadingTex),
    maplist(row_tex, Body, BodyTex),
    append([ ["\\begin{tabular}{", Spec, "}\n\\hline\n", HeadingTex, "\\hline\n"],
             BodyTex,
             [Last, "\\end{tabular}"] ], Parts),
    ( Body == [] -> Last = "" ; Last = "\\hline\n" ),
    atomics_to_string(Parts, Text).

empty_row(N, Row) :-
    length(Row, N),
    maplist(=(""), Row).

cells(Text, Table) :-
    split_string(Text, "\n", "\r", Lines0),
    exclude(blank, Lines0, Lines),
    ( sub_string(Text, _, _, _, "\t") -> Separator = "\t" ; Separator = "|" ),
    maplist(line_cells(Separator), Lines, Table).

line_cells(Separator, Line, Row) :-
    split_string(Line, Separator, " ", Row).

blank(Line) :-
    split_string(Line, "", " \t|", [""]).

pad(Table0, Table) :-
    maplist(length, Table0, Lengths),
    max_list(Lengths, N),
    maplist(pad_row(N), Table0, Table).

pad_row(N, Row0, Row) :-
    length(Row, N),
    append(Row0, Rest, Row),
    maplist(=(""), Rest),
    !.

column_align(Column, r) :-
    exclude(==(""), Column, [C|Cs]),
    maplist(is_number, [C|Cs]),
    !.
column_align(_, l).

%   Also with a decimal comma, a sign or a percentage

is_number(Cell) :-
    split_string(Cell, "", " %+-", [S0]),
    split_string(S0, ".,", "", Parts),
    maplist(digits, Parts).

digits(Part) :-
    string_codes(Part, Cs),
    Cs = [_|_],
    forall(member(C, Cs), code_type(C, digit)).

row_tex(Row, Tex) :-
    maplist(cell_tex, Row, Cells),
    atomic_list_concat(Cells, ' & ', Line),
    atomics_to_string([Line, " \\\\\n"], Tex).

%!  cell_tex(+Cell, -LaTeX)
%   A cell with a command or a formula is LaTeX already: only &, % and #,
%   which would break the table, are escaped. In any other, all the special
%   characters are.

cell_tex(Cell, Tex) :-
    string_codes(Cell, Cs0),
    (   is_latex(Cell) -> Special = `&%#` ; Special = `&%#_$^~` ),
    phrase(escaped(Cs0, Special), Cs),
    string_codes(Tex, Cs).

is_latex(Cell) :-
    (   sub_string(Cell, _, _, _, "\\")
    ;   split_string(Cell, "$", "", Parts),
        length(Parts, N), N > 2, N mod 2 =:= 1
    ),
    !.

escaped([], _) --> [].
escaped([0'\\, C|Cs], Special) --> !, [0'\\, C], escaped(Cs, Special).
escaped([C|Cs], Special) -->
    (   { memberchk(C, Special) }
    ->  (   { memberchk(C, `^~`) } -> [0'\\, C, 0'{, 0'}] ; [0'\\, C] )
    ;   [C]
    ),
    escaped(Cs, Special).
