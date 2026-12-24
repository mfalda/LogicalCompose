/*  LogicalCompose: menu bar, tool bar and shortcuts.

    All three come from the table below, and all call the same methods of the
    window. A shortcut is handled by the window before the text fields see it,
    so it does the same everywhere, instead of the Emacs-like meaning that
    some of these keys have in an XPCE editor. Ctrl+C, X and V are not used.
*/
:- module(lc_commands,
          [ fill_commands/2,        % +Frame, +Dialog
            shortcut_command/2,     % +Event, -Method
            shortcuts_text/1        % -String
          ]).
:- use_module(library(pce)).
:- use_module(library(toolbar)).
:- use_module(library(lists)).

%   command(Menu, Method, Label, Shortcut). Method "-" is a separator.
%   Shortcut is shown in the menu; Canc is handled by the graph, because in
%   a text field it deletes a character.

command(file,   new_project,         'New',                       'Ctrl+N').
command(file,   open_project,        'Open...',                   'Ctrl+O').
command(file,   save,                'Save',                      'Ctrl+S').
command(file,   save_as,             'Save as...',                'Ctrl+Shift+S').
command(file,   -,                   -,                           -).
command(file,   choose_bibliography, 'Bibliography...',           -).
command(file,   -,                   -,                           -).
command(file,   pdf,                 'Create PDF',                'F5').
command(file,   export,              'Create .tex',               -).
command(file,   export_turtle,       'Create .ttl (RDF)',         -).
command(file,   -,                   -,                           -).
command(file,   quit,                'Quit',                      'Ctrl+Q').
command(edit,   undo,                'Undo',                      'Ctrl+Z').
command(edit,   delete_selection,    'Delete',                    'Canc').
command(edit,   -,                   -,                           -).
command(edit,   edit_selected_label, 'Arrow label...',            'F2').
command(edit,   toggle_style,        'Solid / dotted arrow',      'Ctrl+D').
command(insert, new_node,            'New idea',                  'Ctrl+I').
command(view,   auto_layout,         'Auto layout',               'Ctrl+L').
command(view,   toggle_view,         'Edit / rendered text',      'F7').
command(view,   show_latex,          'LaTeX source',              'F6').
command(help,   show_help,           'Quick guide',               'F1').

%   tool(Method, Image, Explanation): images that come with XPCE

tool(new_node,         'tool/pencil.svg',     'New idea (Ctrl+I)').
tool(delete_selection, 'tool/trashcan.svg',   'Delete the selected idea or arrow (Canc)').
tool(undo,             'tool/undo.svg',       'Undo (Ctrl+Z)').
tool(gap, -, -).
tool(open_project,     'tool/open.svg',       'Open (Ctrl+O)').
tool(save,             'tool/save.svg',       'Save (Ctrl+S)').
tool(pdf,              'tool/print.svg',      'Create PDF (F5)').
tool(gap, -, -).
tool(auto_layout,      'tool/distribute.svg', 'Auto layout (Ctrl+L)').

%!  fill_commands(+Frame, +Dialog)

fill_commands(F, D) :-
    send(D, gap, size(4, 2)),
    send(D, append, new(MB, menu_bar)),
    forall(member(Menu, [file, edit, insert, view, help]),
           ( send(MB, append, new(P, popup(Menu))),
             fill_menu(F, Menu, P) )),
    tool_size,
    send(D, append, new(TB, tool_bar(F)), next_row),
    forall(tool(Method, Image, Text),
           (   Method == gap
           ->  send(TB, append, gap)
           ;   send(TB, append,
                    tool_button(message(F, Method), image(Image), string(Text)))
           )),
    send(D, append, new(B, button(toggle_style, message(F, toggle_style))), right),
    send(B, help_message, tag, 'Style of the selected arrow, or of the next ones (Ctrl+D)'),
    send(D, append, new(V, button(toggle_view, message(F, toggle_view))), right),
    send(V, label, 'Text: edit'),
    send(V, help_message, tag, 'Edit the text, or see it as LaTeX renders it (F7)').

fill_menu(F, Menu, P) :-
    forall(command(Menu, Method, Label, Key),
           (   Method == (-)
           ->  send(P, append, gap)
           ;   new(MI, menu_item(Method, message(F, Method), Label)),
               (   Key == (-) -> true ; send(MI, accelerator, Key) ),
               send(P, append, MI)
           )).

%   The images are 24 pixels: scale them with the display, as the fonts

tool_size :-
    logicalcompose:px(24, S),
    get(@pce, convert, tool_button, class, Class),
    send(Class, class_variable_value, size, size(S, S)).

%!  shortcut_command(+Event, -Method) is semidet.

shortcut_command(Ev, Method) :-
    get(Ev, id, Id),
    get(Ev, buttons, Buttons),
    Ctrl is Buttons /\ 1,
    Shift is Buttons /\ 2,
    Alt is Buttons /\ 4,
    Alt =:= 0,
    command(_, Method, _, Key),
    Key \== (-),
    key(Key, Id, Ctrl, Shift),
    !.

key(Key, Id, 0, 0) :-
    atom(Id),
    upcase_atom(Id, Key).                   % f5 and F5
key(Key, Id, 1, Shift) :-
    integer(Id),
    (   Shift =:= 0 -> Prefix = 'Ctrl+' ; Prefix = 'Ctrl+Shift+' ),
    atom_concat(Prefix, Letter, Key),
    atom_length(Letter, 1),
    char_code(Letter, C),
    Id =:= C - 0'@.

%!  shortcuts_text(-String)

shortcuts_text(String) :-
    findall(L, ( command(_, _, Label, Key), Key \== (-),
                 format(atom(L), '  ~w~t~18|~w', [Key, Label]) ), Ls),
    atomic_list_concat(Ls, '\n', A),
    atom_string(A, String).
