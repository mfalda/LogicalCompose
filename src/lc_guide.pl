/*  LogicalCompose: the contents of the Quick guide.

    The text is in docs/guide.html; the shortcuts come from the list of commands.
    XPCE shows them with its own HTML library, which has no style sheets: the
    look is added here to the parsed HTML.
*/
:- module(lc_guide,
          [ guide_html/3            % +Width, +KeyWidth, -HTML
          ]).
:- use_module(library(sgml)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(lc_commands).

:- dynamic guide_file/1.

:- use_module(lc_paths).
:- program_dir(Dir),
   atom_concat(Dir, '/docs/guide.html', File),
   retractall(guide_file(_)),
   assertz(guide_file(File)).

heading_colour('#1f5fa8').              % as the numbers of the nodes

%!  guide_html(+Width, +KeyWidth, -HTML)
%
%   HTML as parsed by load_html/3, for tables of Width pixels whose first
%   column has KeyWidth pixels.

guide_html(Width, KeyWidth, HTML) :-
    guide_file(File),
    load_html(File, [element(html, As, Parts0)], [space(preserve)]),
    append(Before, [element(body, Bs, Body0)|After], Parts0),
    shortcuts_html(Shortcuts),
    append(Body0, Shortcuts, Body1),
    maplist(dressed(Width-KeyWidth), Body1, Body),
    append(Before, [element(body, Bs, Body)|After], Parts),
    HTML = [element(html, As, Parts)].

shortcuts_html([ element(h2, [], [element(a, [name=shortcuts], ['Shortcuts'])])
               | Tables ]) :-
    findall(Menu, command(Menu, _, _, _), Menus0),
    list_to_set(Menus0, Menus),
    findall(Part, ( member(Menu, Menus), menu_html(Menu, Parts),
                    member(Part, Parts) ), Tables).

menu_html(Menu, [ element(h3, [], [Title]), element(table, [], Rows) ]) :-
    findall(element(tr, [], [element(th, [], [Key]), element(td, [], [Label])]),
            ( command(Menu, _, Label, Key), Key \== (-) ), Rows),
    Rows \== [],
    menu_title(Menu, Title).

menu_title(ai, 'AI') :- !.
menu_title(Menu, Title) :-
    atom_concat(Start, Rest, Menu), atom_length(Start, 1), !,
    upcase_atom(Start, Capital),
    atom_concat(Capital, Rest, Title).

%   Colour of the headings, width of the columns, bold first column

dressed(_, element(H, As, Content), element(H, As, [Coloured])) :-
    memberchk(H, [h1, h2, h3]),
    !,
    heading_colour(C),
    Coloured = element(font, [color=C], Content).
dressed(Width-KeyWidth, element(table, As, Rows0),
        element(table, [width=W|As], Rows)) :-
    !,
    TextWidth is Width-KeyWidth,
    atom_number(W, Width),
    atom_number(W1, KeyWidth),
    atom_number(W2, TextWidth),
    findall(Row, ( member(Part, Rows0), table_row(Part, W1-W2, Row) ), Rows).
dressed(_, Part, Part).

table_row(element(tbody, _, Parts), Ws, Row) :-
    member(Part, Parts),
    table_row(Part, Ws, Row).
table_row(element(tr, As, Cells0), Ws, element(tr, As, Cells)) :-
    findall(Cell, ( member(element(Tag, _, Content), Cells0),
                    cell(Tag, Ws, Content, Cell) ), Cells).

%   \ignorespaces: else a cell loses the blank before any other font

cell(th, W-_, Content,
     element(td, [width=W, valign=top], [element(b, [], Content)])).
cell(td, _-W, Content, element(td, [width=W, valign=top], [\ignorespaces|Content])).
