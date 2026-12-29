/*  LogicalCompose: menu bar, tool bar and shortcuts.

    All three come from the table below, and all call the same methods of the
    window. A shortcut is handled by the window before the text fields see it,
    so it does the same everywhere, instead of the Emacs-like meaning that
    some of these keys have in an XPCE editor. Ctrl+C, X and V are not used.
*/
:- module(lc_commands,
          [ fill_commands/2,        % +Frame, +Dialog
            shortcut_command/2,     % +Event, -Method
            command/4,              % ?Menu, ?Method, ?Label, ?Shortcut
            show_state/3            % +ToolBar, +Method, +State
          ]).
:- use_module(library(pce)).
:- use_module(library(toolbar)).
:- use_module(library(pce_image)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_canvas, [px/2]).

%   command(Menu, Method, Label, Shortcut). Method "-" is a separator.
%   Shortcut is shown in the menu; Canc is handled by the graph, because in
%   a text field it deletes a character.

command(file,   new_project,         'New',                       'Ctrl+N').
command(file,   new_from_blueprint,  'New from blueprint',        -).
command(file,   open_project,        'Open...',                   'Ctrl+O').
command(file,   open_recent,         'Open recent',               -).
command(file,   save,                'Save',                      'Ctrl+S').
command(file,   save_as,             'Save as...',                'Ctrl+Shift+S').
command(file,   save_package,        'Save as package...',        -).
command(file,   -,                   -,                           -).
command(file,   edit_article,        'Title and authors...',      'Ctrl+T').
command(file,   choose_bibliography, 'Bibliography...',           -).
command(file,   -,                   -,                           -).
command(file,   pdf,                 'Create PDF',                'F5').
command(file,   export,              'Create .tex',               -).
command(file,   export_turtle,       'Create .ttl (RDF)',         -).
command(file,   -,                   -,                           -).
command(file,   quit,                'Quit',                      'Ctrl+Q').
command(edit,   undo,                'Undo',                      'Ctrl+Z').
command(edit,   redo,                'Redo',                      'Ctrl+Y').
command(edit,   delete_selection,    'Delete',                    'Canc').
command(edit,   -,                   -,                           -).
command(edit,   find,                'Find and replace...',       'Ctrl+F').
command(edit,   find_next,           'Find next',                 'F3').
command(edit,   -,                   -,                           -).
command(edit,   edit_variables,      'Variables...',              'F10').
command(edit,   recalculate,         'Recalculate R and Python values', 'Shift+F10').
command(edit,   -,                   -,                           -).
command(edit,   selected_kind,       'Kind of idea',              -).
command(edit,   edit_selected_note,  'Note of the idea...',       'Shift+F2').
command(edit,   -,                   -,                           -).
command(edit,   edit_selected_arrow, 'Label and reason of the arrow...', 'F2').
command(edit,   toggle_style,        'Solid / dotted arrow',      'Ctrl+D').
command(edit,   write_links,         'Write arrows in the texts', -).
command(edit,   -,                   -,                           -).
command(edit,   reread_selected,     'Transition read again',     'Ctrl+R').
command(edit,   reread_all,          'All transitions read again', -).
command(insert, new_node,            'New idea',                  'Ctrl+I').
command(insert, new_abstract,        'Abstract',                  -).
command(insert, new_figure,          'Figure...',                 -).
command(insert, new_table,           'Table...',                  -).
command(insert, new_equation,        'Equation',                  -).
command(insert, -,                   -,                           -).
command(insert, insert_citation,     'Citation...',               -).
command(insert, insert_reference,    'Reference...',              -).
command(insert, -,                   -,                           -).
command(insert, bold,                'Bold',                      'Ctrl+B').
command(insert, emphasis,            'Emphasis',                  'Ctrl+E').
command(view,   auto_layout,         'Auto layout',               'Ctrl+L').
command(view,   fit_graph,           'Fit graph',                 'F8').
command(view,   zoom_in,             'Zoom in',                   'Ctrl++').
command(view,   zoom_out,            'Zoom out',                  'Ctrl+-').
command(view,   actual_size,         'Zoom 100%',                 'Ctrl+0').
command(view,   -,                   -,                           -).
command(view,   toggle_refs,         'Show / hide ref arrows',    'F9').
command(view,   toggle_links,        'Highlight what is linked to the idea', 'Shift+F9').
command(view,   toggle_view,         'Edit / rendered text',      'F7').
command(view,   toggle_full,         'Text box as high as the panel', 'Shift+F7').
command(view,   toggle_problems,     'Show / hide errors and warnings', 'F4').
command(view,   toggle_arrows,       'Show / hide arrows and reasons', 'Shift+F4').
command(view,   show_in_pdf,         'Show in the PDF',           'Ctrl+J').
command(view,   show_latex,          'LaTeX source',              'F6').
command(ai,     ask_ai,              'Ask about the selected idea...', 'Ctrl+G').
command(ai,     -,                   -,                           -).
command(ai,     create_abstract,     'Create an abstract',        -).
command(ai,     create_conclusions,  'Create the conclusions',    -).
command(ai,     find_gaps,           'Find gaps and logical jumps', -).
command(ai,     check_message,       'Check the central message', -).
command(ai,     -,                   -,                           -).
command(ai,     explain_arrows,      'Explain the arrow, or all of them', -).
command(ai,     accept_whys,         'Accept all the reasons',    -).
command(ai,     -,                   -,                           -).
command(ai,     accept_selected,     'Clear the grey: accept the proposal', -).
command(ai,     stop_ai,             'Stop the answer',           -).
command(ai,     -,                   -,                           -).
command(ai,     choose_model,        'Choose the model...',       -).
command(help,   show_help,           'Quick guide',               'F1').
command(help,   about,               'About LogicalCompose',      -).

:- use_module(lc_paths).
:- program_dir(Dir),
   atom_concat(Dir, '/icons', Icons),
   pce_image_directory(Icons).

%   tool(Method, Look, Explanation): Look is an image, from XPCE or from icons, or
%   a list with the text to show, or state(S): the button shows a state, at the
%   start S, with the image and the explanation in state/4. The order is that of
%   the menus.

tool(new_project,      'new.svg',            'New project (Ctrl+N)').
tool(open_project,     'tool/open.svg',       'Open (Ctrl+O)').
tool(save,             'save.svg',            'Save (Ctrl+S)').
tool(edit_article,     'tool/user.svg',       'Title, authors and journal template (Ctrl+T)').
tool(pdf,              'tool/print.svg',      'Create PDF (F5)').
tool(undo,             'tool/undo.svg',       'Undo (Ctrl+Z)').
tool(redo,             'redo.svg',           'Redo what was undone (Ctrl+Y)').
tool(delete_selection, 'tool/trashcan.svg',   'Delete the selected idea or arrow (Canc)').
tool(find,             'find.svg',           'Find and replace (Ctrl+F)').
tool(edit_variables,   'variables.svg',      'Variables: your own commands for the texts (F10)').
tool(recalculate,      'recalculate.svg',    'Recalculate the variables computed with R or Python (Shift+F10)').
tool(toggle_style,     state(solid),         '').
tool(new_node,         'tool/pencil.svg',     'New idea (Ctrl+I)').
tool(new_figure,       'figure.svg',         'New figure from an image file, or another image for the selected one').
tool(new_table,        'table.svg',          'New table: its rows and columns, or its cells').
tool(auto_layout,      'tool/distribute.svg', 'Auto layout (Ctrl+L)').
tool(toggle_links,     'links.svg',          'Highlight the ideas and arrows linked to the selected idea (Shift+F9, or double-click the idea)').
tool(toggle_view,      state(edit),          '').
tool(show_in_pdf,      'show-pdf.svg',       'Show the selected idea in the PDF (Ctrl+J)').
tool(toggle_problems,  'sign_alert.svg',      'Show or hide the errors and warnings (F4)').
tool(toggle_arrows,    'arrows.svg',         'Show or hide the list of the arrows, with their reasons (Shift+F4)').
tool(ask_ai,           ['AI'],               'Ask the AI about the selected idea (Ctrl+G)').

%   state(Method, State, Image, Explanation)

state(toggle_style, solid,  'arrow-solid.svg',
      'Arrow, the selected one or the next ones: solid. Click for dotted (Ctrl+D)').
state(toggle_style, dotted, 'arrow-dotted.svg',
      'Arrow, the selected one or the next ones: dotted. Click for solid (Ctrl+D)').
state(toggle_view,  edit,   'text-edit.svg',
      'Texts: edit. Click to see them as LaTeX renders them (F7)').
state(toggle_view,  view,   'text-view.svg',
      'Texts: as LaTeX renders them. Click to edit them (F7)').

%!  fill_commands(+Frame, +Dialog)

fill_commands(F, D) :-
    send(D, gap, size(4, 2)),
    send(D, append, new(MB, menu_bar)),
    forall(member(Menu, [file, edit, insert, view, ai, help]),
           ( new(P, popup(Menu)),
             ( Menu == ai -> send(P, label, 'AI') ; true ),
             send(P, slot, accelerator_font, normal),   % @nil by default: no shortcuts
             send(P, accelerator_colour, @default),     % as the label, also on blue
             send(MB, append, P),
             fill_menu(F, Menu, P) )),
    tool_size,
    findall(Menu-Method, ( command(Menu, Method, _, _), tool(Method, _, _) ), Tools),
    new(TB, device),                        % class tool_bar makes all buttons
    send(TB, name, tool_bar),               % as wide as the widest one
    foldl(add_tool(F, TB), Tools, file-0, _),
    send(D, append, TB, next_row).

%   Row of buttons, all of the same height, with a line where the menu changes

add_tool(F, TB, Menu-Method, Menu0-X0, Menu-X) :-
    px(30, H),
    px(6, Gap),
    (   Menu == Menu0
    ->  X1 = X0
    ;   LX is X0+Gap-2,                         % 2 already follow each button
        send(TB, display, new(L, line(LX, 2, LX, H-2))),
        send(L, colour, '#909090'),
        X1 is LX+Gap
    ),
    tool(Method, Look, Text),
    (   Look = [Label]
    ->  new(B, button(Method, message(F, Method))),
        send(B, label, Label),
        send(B, help_message, tag, Text),
        get(B, width, W)                    % its own height
    ;   W = H,
        (   Look = state(State) -> state(Method, State, Image, _) ; Image = Look ),
        new(B, tool_button(message(F, Method), image(Image), string(Text), @default, Method)),
        send(B, size, size(W, H))
    ),
    send(TB, display, B, point(X1, 0)),
    ( Look = state(State0) -> show_state(TB, Method, State0) ; true ),
    X is X1+W+2.

%!  show_state(+ToolBar, +Method, +State)
%   Image and explanation of a button that shows a state

show_state(TB, Method, State) :-
    get(TB, member, Method, B),
    (   get(B, attribute, state, State)
    ->  true
    ;   state(Method, State, File, Text),
        get(B, size, size(W, H)),
        get(B, class_variable_value, size, Size),
        get(image(File), scale, Size, Image),
        send(B, label, Image),
        send(B, size, size(W, H)),
        send(B, help_message, tag, Text),
        send(B, attribute, state, State)
    ).

fill_menu(F, Menu, P) :-
    forall(command(Menu, Method, Label, Key),
           (   Method == (-)
           ->  send(P, append, gap)
           ;   submenu(Method, Fill)
           ->  send(P, append, new(Sub, popup(Label, message(F, Method, @arg1)))),
               send(Sub, update_message, message(F, Fill, Sub))
           ;   new(MI, menu_item(Method, message(F, Method), Label)),
               (   Key == (-) -> true ; send(MI, accelerator, Key) ),
               send(P, append, MI)
           )).

%   submenu(Method, Fill): Fill writes the choices when the submenu opens, and
%   Method gets the one chosen

submenu(new_from_blueprint, fill_blueprints).
submenu(open_recent,   fill_recent).
submenu(selected_kind, fill_kinds).

%   The images are 24 pixels: scale them with the display, as the fonts

tool_size :-
    px(24, S),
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
key(Key, Id, 0, 2) :-
    atom(Id),
    upcase_atom(Id, Up),
    atom_concat('Shift+', Up, Key).
key(Key, Id, 1, _) :-                       % "+" may be Shift and "=", or alone
    memberchk(Id-Key, [0'+ -'Ctrl++', 0'= -'Ctrl++', 0'- -'Ctrl+-']).
key(Key, Id, 1, Shift) :-
    integer(Id),
    (   Shift =:= 0 -> Prefix = 'Ctrl+' ; Prefix = 'Ctrl+Shift+' ),
    atom_concat(Prefix, Letter, Key),
    atom_length(Letter, 1),
    char_code(Letter, C),
    (   char_type(Letter, digit) -> Id =:= C ; Id =:= C - 0'@ ).
