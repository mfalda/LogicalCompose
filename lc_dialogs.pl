/*  LogicalCompose: dialogs, the LaTeX preview, the list of problems and
    arrows, and the AI bar.
*/
:- module(lc_dialogs, []).
:- encoding(utf8).
:- use_module(library(pce)).
:- use_module(library(hyper)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(broadcast)).
:- use_module(lc_canvas).
:- use_module(lc_model).
:- use_module(lc_session).
:- use_module(lc_config).
:- use_module(lc_latex).
:- use_module(lc_problems).
:- use_module(lc_article).
:- use_module(lc_variables).
:- use_module(lc_code).
:- use_module(lc_insert).


:- pce_begin_class(lc_preview, view, "Observer: the generated LaTeX").

initialise(V) :->
    send_super(V, initialise, size := size(80, 30)),
    send(V, editable, @off),
    listen(V, lc(document(_)), send(V, show_doc)),
    listen(V, lc(text(_, _)), send(V, show_doc)),
    listen(V, lc(marks), send(V, show_doc)),
    send(V, show_doc).

unlink(V) :->
    unlisten(V),
    send_super(V, unlink).

show_doc(V) :->
    session_article_doc(Doc),
    doc_body(Doc, Body),
    send(V, contents, Body),
    send(V, editable, @off).

:- pce_end_class(lc_preview).


                /*******************************
                *      TITLE AND AUTHORS       *
                *******************************/

:- pce_begin_class(lc_problem_list, browser, "All the errors and warnings").

variable(shown_height, int*, get, "Height to go back to, if hidden").
variable(mode,         {problems,arrows} := problems, get, "What the list shows").
variable(arrows,       prolog, get, "The arrows, as listed").

initialise(B) :->
    config(problems, lines, Lines),
    send_super(B, initialise, 'Problems', size(100, Lines)),
    send(B, name, problems),
    forall(member(Why, [error, warning]),
           ( config(colours, Why, Name),
             send(B, style, Why, style(background := colour(Name))) )),
    config(colours, proposal, Grey),
    send(B, style, proposal, style(background := colour(Grey))),
    send(B, select_message, message(B, go, @arg1)),
    send(B, open_message, message(B, open_item, @arg1)),
    listen(B, lc(problems), send(B, fill)),
    listen(B, lc(document(_)), send(B, fill)),      % other titles or numbers
    send(B, fill).

unlink(B) :->
    unlisten(B),
    send(B, clear),                         % see lc_popup
    send_super(B, unlink).

mode(B, Mode:{problems,arrows}) :->
    send(B, slot, mode, Mode),
    send(B, fill).

fill(B) :->
    (   get(B, mode, arrows)
    ->  send(B, fill_arrows)
    ;   send(B, fill_problems)
    ).

fill_arrows(B) :->
    "The doubtful ones first, then those to be checked, those without a reason, the others"::
    (   get(B, selection, DI), DI \== @nil,
        get(B, arrows, Old), get(DI, key, K), nth1(K, Old, Selected)
    ->  true
    ;   Selected = none
    ),
    session_doc(Doc),
    reasons(Doc, Rows),
    findall(E, member(row(_, E, _), Rows), Es),
    send(B, slot, arrows, Es),
    send(B, clear),
    (   Rows == []
    ->  send(B, append, dict_item(0, 'No arrows'))
    ;   forall(nth1(I, Rows, row(By, _, Line)),
               ( row_style(By, Style),
                 send(B, append, dict_item(I, Line, @nil, Style)) ))
    ),
    (   nth1(N, Es, Selected)
    ->  get(B, member, N, Item),
        send(B, selection, Item),
        send(B, normalise, Item)
    ;   true
    ).

fill_problems(B) :->
    problems(Problems),
    session_doc(Doc),
    doc_order(Doc, Ids),
    send(B, clear),
    (   Problems == []
    ->  send(B, append,
             dict_item(0, 'No problems. After "Create PDF" (F5), those found by LaTeX are listed here as well'))
    ;   forall(nth1(I, Problems, problem(Why, Id, Msg)),
               ( problem_text(Doc, Ids, Why, Id, Msg, Label),
                 send(B, append, new(DI, dict_item(I, Label, @nil, Why))),
                 send(DI, attribute, ident, Id) ))
    ).

go(B, Item:dict_item) :->
    "Click: go to the idea or the arrow, in the middle of the graph"::
    (   get(B, mode, arrows)
    ->  (   get(B, arrows, Es), get(Item, key, I), nth1(I, Es, e(A, S, Style))
        ->  send(B?frame, select_edge, A, S, Style),
            send(B?frame?canvas, centre, [A,S])
        ;   true
        )
    ;   get(Item, attribute, ident, Id)
    ->  (   Id =:= 0
        ->  send(B?frame, report, status,
                 'This is not in an idea, but in the preamble, the title or the references')
        ;   send(B?frame, go_to_box, Id),
            send(B?frame?canvas, centre, [Id])
        )
    ;   true
    ).

open_item(B, Item:dict_item) :->
    "Double-click on an arrow: its label and reason"::
    (   get(B, mode, arrows),
        get(B, arrows, Es), get(Item, key, I), nth1(I, Es, e(A, S, Style))
    ->  send(B?frame, edit_arrow, A, S, Style)
    ;   true
    ).

:- pce_end_class(lc_problem_list).

row_style(doubt,  warning).
row_style(ai,     proposal).
row_style(none,   @default).
row_style(author, @default).

%   row(By, e(From, To, Style), Line) for each arrow, in text order in each group

reasons(Doc, Rows) :-
    Doc = doc(_, As, _),
    doc_order(Doc, Ids),
    findall(k(R, NA, NB)-row(By, e(A, B, Style), Line),
            ( member(arrow(A, B, Style, Label), As),
              ( arrow_why(Doc, A-B, Style, why(Text, By)) -> true ; Text = "", By = none ),
              nth1(R, [doubt, ai, none, author], By),
              nth1(NA, Ids, A), nth1(NB, Ids, B),
              title(Doc, A, TA), title(Doc, B, TB),
              state_name(By, State),
              ( Label == "" -> L = "to" ; L = Label ),
              format(string(Line), "~w   ~w ~w  [~w]  ~w ~w:  ~w", [State, NA, TA, L, NB, TB, Text]) ),
            Pairs0),
    keysort(Pairs0, Pairs),
    pairs_values(Pairs, Rows).

state_name(doubt,  'Doubtful').
state_name(ai,     'To check').
state_name(none,   'No reason').
state_name(author, 'Reason').

problem_text(Doc, Ids, Why, Id, Msg, Label) :-
    ( Why == error -> Name = 'Error' ; Name = 'Warning' ),
    (   nth1(N, Ids, Id)
    ->  title(Doc, Id, T),
        format(string(Label), "~w   ~w ~w:  ~w", [Name, N, T, Msg])
    ;   format(string(Label), "~w   ~w", [Name, Msg])
    ).


:- pce_begin_class(lc_article_dialog, dialog, "Title, authors and template").

no_template('As in the preamble file').

initialise(D, F:frame) :->
    send_super(D, initialise, 'Title and authors'),
    new(_, partof_hyper(F, D, article_dialog, main_window)),
    send(D, transient_for, F),
    session_article(article(Title, Authors, Template, Keywords)),
    keywords_text(Keywords, KeywordsText),
    send(D, append, new(TI, text_item(title, Title))),
    send(TI, label, 'Title:'),
    send(TI, length, 70),
    send(D, append, new(M, menu(template, cycle))),
    send(M, label, 'Template:'),
    no_template(None),
    send(M, append, None),
    templates(Pairs),
    forall(member(Name-_, Pairs), send(M, append, Name)),
    (   Template \== "", \+ memberchk(Template-_, Pairs)
    ->  send(M, append, Template)           % no longer in the .ini
    ;   true
    ),
    (   Template == "" -> send(M, selection, None) ; send(M, selection, Template) ),
    send(D, append, new(KI, text_item(keywords, KeywordsText))),
    send(KI, label, 'Keywords:'),
    send(KI, length, 70),
    send(D, append, label(hint, 'Authors: the name, then affiliation and e-mail on the lines below, as they are to be printed.\nAn empty line before the next author.')),
    send(D, append, new(E, editor(@default, 70, 8))),
    send(E, name, authors),
    authors_text(Authors, Text),
    send(E, contents, Text),
    send(D, append, button(ok, message(D, accept))),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, resize_message, @nil).

accept(D) :->
    get(D, member, title, TI),
    get(TI, selection, V1), plain_text(V1, T0),
    normalize_space(string(Title), T0),
    get(D, member, template, M),
    get(M, selection, V3), plain_text(V3, Sel),
    (   no_template(None), atom_string(None, Sel) -> Template = "" ; Template = Sel ),
    get(D, member, authors, E),
    get(E, contents, V2), plain_text(V2, Text),
    text_authors(Text, Authors),
    get(D, member, keywords, KI),
    get(KI, selection, V4), plain_text(V4, KeywordsText),
    text_keywords(KeywordsText, Keywords),
    send(D, destroy),
    session_set_article(article(Title, Authors, Template, Keywords)).

:- pce_end_class(lc_article_dialog).



:- pce_begin_class(lc_variables_dialog, dialog, "The author's variables").

variable(editing, prolog := none, get, "Name of the one in the fields").
variable(idea,    int*,           get, "Its variables stand out").

initialise(D, F:frame) :->
    send_super(D, initialise, 'Variables'),
    new(_, partof_hyper(F, D, variables, main_window)),
    send(D, transient_for, F),
    send(D, append, label(hint, 'Write \\name{} in the texts: the list after \\ suggests it.')),
    send(D, append, new(B, list_browser(@default, 80, 11))),
    send(B, name, variables),
    send(B, select_message, message(D, edit, @arg1?key)),
    send(B, style, used, style(font := bold)),
    send(D, append, new(NI, text_item(name, ''))),
    send(NI, label, 'Name:  \\'),
    send(NI, length, 25),
    send(D, append, new(L, menu(computed, cycle, message(D, language, @arg1)))),
    send(L, label, 'Written in:'),
    forall(member(Value-Text, [latex-'LaTeX', r-'R', python-'Python']),
           send(L, append, menu_item(Value, @default, Text))),
    send(D, append, new(M, menu(arguments, cycle))),
    send(M, label, 'Arguments:'),
    forall(between(0, 9, I), send(M, append, I)),
    send(D, append, new(DI, text_item(definition, ''))),
    send(DI, label, 'Stands for:'),
    send(DI, length, 60),
    send(D, append, label(code_hint, 'R or Python code: the value of its last line is the value of the variable')),
    send(D, append, new(E, editor(@default, 70, 7))),
    send(E, name, code),
    send(D, append, new(R, label(reporter)), next_row),
    send(R, length, 60),
    send(D, append, button(save, message(D, save))),
    send(D, append, button(new, message(D, empty))),
    send(D, append, button(delete, message(D, remove))),
    send(D, append, button(move_up, message(D, move, up))),
    send(D, append, button(move_down, message(D, move, down))),
    send(D, append, button(recalculate, message(D, recalculate))),
    send(D, append, button(close, message(D, destroy))),
    send(D, default_button, save),
    send(D, resize_message, @nil),
    listen(D, lc(document(_)), send(D, fill)),
    listen(D, lc(text(_, _)), send(D, fill)),
    listen(D, lc(marks), send(D, fill)),
    send(D, empty).

language(D, L:name) :->
    "Code fields for R and Python, the others for LaTeX"::
    ( L == latex -> LaTeX = @on, Code = @off ; LaTeX = @off, Code = @on ),
    send(?(D, member, arguments), active, LaTeX),
    send(?(D, member, definition), editable, LaTeX),
    get(D, member, code, E),
    send(E, editable, Code),
    ( Code == @on -> Background = white ; Background = colour('#e8e8e8') ),
    send(E, background, Background),
    ( Code == @on -> send(?(D, member, arguments), selection, 0) ; true ).

unlink(D) :->
    unlisten(D),
    send_super(D, unlink).

show_idea(D, Id:[int]) :->
    "Those of the idea in bold, and the first one in the fields"::
    ( Id == @default -> send(D, slot, idea, @nil) ; send(D, slot, idea, Id) ),
    send(D, fill),
    (   Id \== @default,
        session_doc(Doc),
        idea_variables(Doc, Id, [variable(Name, _, _)|_])
    ->  title(Doc, Id, T),
        send(D, edit, Name),
        send(D, report, status, 'In bold: those in "%s"', T)
    ;   true
    ).

fill(D) :->
    "The list, also after an Undo"::
    get(D, member, variables, B),
    session_variables(Vs),
    session_doc(Doc),
    (   get(D, idea, Id), Id \== @nil -> idea_variables(Doc, Id, Used) ; Used = [] ),
    send(B, clear),
    listed(Vs, Listed),
    session_stale(Stale),
    forall(member(V, Listed),
           ( V = variable(Name, _, _),
             variable_line(V, Line0),
             code_mark(Name, Stale, Line0, Line),
             session_variable_uses(Name, Uses),
             include(integer, Uses, Ideas),
             length(Ideas, N),
             ( N =:= 0 -> Where = "not used" ; N =:= 1 -> Where = "in 1 idea"
             ; format(string(Where), "in ~d ideas", [N]) ),
             format(string(Label), "~w     (~w)", [Line, Where]),
             ( memberchk(V, Used) -> Style = used ; Style = @default ),
             send(B, append, dict_item(Name, Label, @nil, Style)) )),
    get(D, editing, Now),
    (   Now \== none, memberchk(variable(Now, _, _), Vs)
    ->  atom_string(Key, Now),
        get(B, member, Key, Item),
        send(B, selection, Item),
        send(B, normalise, Item)
    ;   send(D, slot, editing, none)
    ).

edit(D, Name0:name) :->
    "Put a variable in the fields"::
    atom_string(Name0, Name),
    session_variables(Vs),
    memberchk(variable(Name, N, Def), Vs),
    send(D, slot, editing, Name),
    send(?(D, member, name), selection, Name),
    send(?(D, member, arguments), selection, N),
    send(?(D, member, definition), selection, Def),
    session_codes(Codes),
    ( memberchk(code(Name, Language, Code, _), Codes) -> true ; Language = latex, Code = "" ),
    send(D, set_code, Language, Code),
    get(D, member, variables, B),
    send(B, selection, Name0),
    (   session_code_error(Name, Error)
    ->  send(D, report, warning, '%s', Error)
    ;   send(D, report, status, '')
    ).

set_code(D, Language:name, Code:prolog) :->
    send(?(D, member, computed), selection, Language),
    send(?(D, member, code), contents, Code),
    send(D, language, Language).

empty(D) :->
    "Empty fields, for a new one"::
    send(D, slot, editing, none),
    send(?(D, member, name), selection, ''),
    send(?(D, member, arguments), selection, 0),
    send(?(D, member, definition), selection, ''),
    send(D, set_code, latex, ""),
    send(D, fill),
    send(?(D, member, variables), selection, @nil),
    send(D, report, status, ''),
    send(D, keyboard_focus, ?(D, member, name)).

fields(D, Fields:prolog) :<-
    "variable/3 and the code, or none, as written in the fields"::
    get(?(D, member, name), selection, V1), plain_text(V1, Name0),
    split_string(Name0, "", " \t\\", [Name]),
    get(?(D, member, computed), selection, Language),
    (   Language == latex
    ->  get(?(D, member, arguments), selection, N),
        get(?(D, member, definition), selection, V2), plain_text(V2, Def0),
        split_string(Def0, "", " \t", [Def]),
        Code = none
    ;   N = 0,
        get(D, editing, Old),
        session_variables(Vs),
        ( memberchk(variable(Old, _, Def), Vs) -> true ; unknown_value(Def) ),
        get(?(D, member, code), contents, V3), plain_text(V3, Text0),
        split_string(Text0, "", "\r\n", [Text1]),
        split_string(Text1, "\n", "\r", Lines),
        atomics_to_string(Lines, "\n", Text),
        Code = Language-Text
    ),
    Fields = fields(variable(Name, N, Def), Code).

changed(D) :->
    "The fields differ from the variable they are about"::
    get(D, fields, fields(Variable, Code)),
    get(D, editing, Old),
    \+ stored(Old, Variable, Code).

save(D) :->
    "Add the variable in the fields, or change the selected one"::
    send(D, commit_texts),
    get(D, editing, Old),
    get(D, fields, fields(Variable, Code)),
    Variable = variable(Name, N, _),
    session_variables(Vs),
    preamble_text(Preamble),
    (   stored(Old, Variable, Code)
    ->  send(D, report, status, 'Nothing has changed')
    ;   variable_problem(Variable, Old, Vs, Preamble, Message)
    ->  send(D, report, warning, '%s', Message)
    ;   Code = _-Text, split_string(Text, "", " \t\r\n", [""])
    ->  send(D, report, warning, 'Write the code')
    ;   session_end_edit,
        ( memberchk(variable(Old, N0, _), Vs) -> true ; N0 = N ),
        session_set_code(Old, Variable, Code, Result),
        (   Result == ok
        ->  send(D, slot, editing, Name),
            send(D, fill),
            session_variable_uses(Name, Uses),
            (   N0 \== N, Uses \== []
            ->  send(D, report, warning,
                     'Saved, but \\%s is already in use: check its arguments there', Name)
            ;   Code \== none
            ->  send(D, report, status, 'Saved: Recalculate gives it its value')
            ;   Old \== none, Old \== Name
            ->  send(D, report, status, 'Now \\%s, also in the texts', Name)
            ;   send(D, report, status, 'Saved')
            )
        ;   send(D, refused, Old, Result)
        )
    ).

move(D, Where:name) :->
    "The order in which the codes run"::
    get(D, editing, Name),
    (   Name \== none, session_move_code(Name, Where)
    ->  send(D, report, status, '')
    ;   send(D, report, status, 'Select a variable in R or Python that can go %s', Where)
    ).

recalculate(D) :->
    "Keep what is in the fields, then run all the codes"::
    (   get(D, fields, fields(variable(Name, _, _), Code)), Code \== none, Name \== "",
        send(D, changed)
    ->  send(D, save)
    ;   true
    ),
    (   get(D, fields, fields(_, C)), C \== none, send(D, changed)
    ->  true                                    % the reason is on the screen
    ;   send(D?main_window, recalculate)
    ).

remove(D) :->
    "Delete the selected one; its value takes its place in the texts"::
    send(D, commit_texts),
    get(D, editing, Old),
    (   Old == none
    ->  send(D, report, status, 'Select a variable first')
    ;   session_end_edit,
        session_variable_uses(Old, Uses),
        session_set_code(Old, none, none, Result),
        (   Result == ok
        ->  send(D, empty),
            (   Uses == []
            ->  send(D, report, status, 'Deleted \\%s', Old)
            ;   send(D, report, status, 'Deleted \\%s: its value is now in the texts. Undo brings it back', Old)
            )
        ;   send(D, refused, Old, Result)
        )
    ).

commit_texts(D) :->
    "What is being written in the main window is not lost"::
    ( get(D, main_window, F) -> send(F, commit) ; true ).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

refused(D, Name:name, Why:prolog) :->
    (   Why == article
    ->  send(D, report, warning,
             '\\%s is in File > Title and authors, which Undo does not cover: change it there first', Name)
    ;   Why == arguments
    ->  send(D, report, warning,
             '\\%s has arguments and is still in use: take it out of the texts first', Name)
    ;   Why = proposal(Id),
        session_doc(Doc),
        title(Doc, Id, T),
        send(D, report, warning,
             '\\%s is in a passage in grey of "%s": accept it or put the original back first', Name, T)
    ).

:- pce_end_class(lc_variables_dialog).

stored(Old, Variable, Code) :-
    Variable = variable(Old, _, _),
    session_variables(Vs),
    memberchk(Variable, Vs),
    session_codes(Codes),
    (   memberchk(code(Old, L, T, _), Codes) -> Code == L-T ; Code == none ).

unknown_value("\\textbf{??}").

%   Those in LaTeX by name, then the computed ones in the order in which they run

listed(Vs, Listed) :-
    session_codes(Codes),
    exclude({Codes}/[variable(N, _, _)]>>memberchk(code(N, _, _, _), Codes), Vs, Plain),
    findall(V, ( member(code(N, _, _, _), Codes), V = variable(N, _, _), memberchk(V, Vs) ),
            Computed),
    append(Plain, Computed, Listed).

code_mark(Name, Stale, Line0, Line) :-
    session_codes(Codes),
    (   memberchk(code(Name, Language, _, _), Codes)
    ->  code_language(Language, Label),
        (   session_code_error(Name, _) -> State = ", failed"
        ;   memberchk(Name, Stale) -> State = ", to be calculated"
        ;   State = ""
        ),
        format(string(Line), "~w   [~w~w]", [Line0, Label, State])
    ;   Line = Line0
    ).


                /*******************************
                *        BEFORE IT RUNS        *
                *******************************/

:- pce_begin_class(lc_consent_dialog, dialog, "Allow the code of a project to run").

initialise(D, F:frame, Codes:prolog) :->
    send_super(D, initialise, 'Run this code?'),
    send(D, transient_for, F),
    send(D, modal, transient),
    send(D, append, label(hint1, 'This project computes variables with code, which can do anything on this computer.')),
    send(D, append, label(hint2, 'Run it only if you wrote it or you trust where the project comes from.')),
    send(D, append, new(E, editor(@default, 70, 15))),
    findall(Part,
            ( member(code(Name, Language, Code, _), Codes),
              code_language(Language, Label),
              format(string(Part), "# \\~w (~w)~n~w~n~n", [Name, Label, Code]) ),
            Parts),
    atomics_to_string(Parts, All),
    send(E, contents, All),
    send(E, editable, @off),
    send(E, caret, 0),
    send(D, append, button(run_it, message(D, return, @on))),
    send(D, append, button(cancel, message(D, return, @off))),
    send(D, done_message, message(D, return, @off)) .

:- pce_end_class(lc_consent_dialog).

:- pce_begin_class(lc_stale_dialog, dialog, "Values out of date before a PDF").

initialise(D, F:frame, Names:prolog) :->
    send_super(D, initialise, 'Values out of date'),
    send(D, transient_for, F),
    send(D, modal, transient),
    atomic_list_concat(Names, ', \\', List),
    format(string(Text), "Not calculated since the code changed: \\~w", [List]),
    send(D, append, label(hint, Text)),
    send(D, append, button(calculate_now, message(D, return, now))),
    send(D, append, button(use_old_values, message(D, return, old))),
    send(D, append, button(cancel, message(D, return, cancel))),
    send(D, default_button, calculate_now).

:- pce_end_class(lc_stale_dialog).




:- pce_begin_class(lc_model_dialog, dialog, "The models of Ollama").

variable(next, prolog, get, "What to do then: ask(Id, Command) or none").

initialise(D, F:frame, Models:prolog, Next:prolog) :->
    send_super(D, initialise, 'Model for the AI'),
    new(_, partof_hyper(F, D, model_dialog, main_window)),
    send(D, transient_for, F),
    send(D, slot, next, Next),
    length(Models, N),
    Rows is max(4, min(15, N)),
    send(D, append, new(B, list_browser(@default, 60, Rows))),
    send(B, name, models),
    forall(member(model(Name, Where), Models),
           ( (   Where == cloud
             ->  atom_concat(Name, '   (cloud: your text would leave this computer)', Text)
             ;   Text = Name
             ),
             send(B, append, dict_item(Name, Text)) )),
    config(ai, model, Current),
    (   get(B, member, Current, Item)
    ->  send(B, selection, Item), send(B, normalise, Item)
    ;   true
    ),
    send(B, open_message, message(D, accept)),
    send(D, append, label(hint, 'The choice is written in logicalcompose.ini.')),
    send(D, append, button(ok, message(D, accept))),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, default_button, ok).

accept(D) :->
    get(D, member, models, B),
    ( get(B, selection, Item), Item \== @nil
    -> get(Item, key, Model),
        get(D, next, Next),
        get(D, main_window, F),
        send(D, destroy),
        send(F, model_chosen, Model, Next)
    ; send(D, report, warning, 'Choose a model')
    ).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

:- pce_end_class(lc_model_dialog).


:- pce_begin_class(lc_arrow_dialog, dialog, "Label and reason of an arrow").

variable(arrow, prolog, get, "a(From, To, Style)").

initialise(D, F:frame, Arrow:prolog) :->
    send_super(D, initialise, 'Arrow'),
    new(_, partof_hyper(F, D, arrow_dialog, main_window)),
    send(D, transient_for, F),
    send(D, slot, arrow, Arrow),
    Arrow = a(A, B, Style),
    session_doc(Doc),
    Doc = doc(_, As, _),
    memberchk(arrow(A, B, Style, Label), As),
    ( arrow_why(Doc, A-B, Style, why(Text, By)) -> true ; Text = "", By = none ),
    title(Doc, A, TA), title(Doc, B, TB),
    format(string(Names), "From \"~w\" to \"~w\"", [TA, TB]),
    send(D, append, label(names, Names)),
    send(D, append, new(TI, text_item(label, Label))),
    send(TI, label, 'Label:'),
    send(TI, length, 40),
    arrow_labels(Pairs),
    findall(L, member(L-_, Pairs), Labels),
    Chain =.. [chain|Labels],
    send(TI, value_set, Chain),
    written_by(By, Hint),
    send(D, append, label(hint, Hint)),
    send(D, append, new(E, editor(@default, 70, 6))),
    send(E, name, why),
    send(E, wrap, word),
    send(E, contents, Text),
    send(D, append, button(ok, message(D, accept, @off))),
    (   By == ai
    ->  send(D, append, button(accept_reason, message(D, accept, @on)))
    ;   true
    ),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, resize_message, @nil).

written_by(none,   'Reason, not printed in the article:').
written_by(author, 'Reason, not printed in the article:').
written_by(ai,     'Reason written by the AI, to be checked:').
written_by(doubt,  'The AI has a doubt: write your reason, or empty this text if the arrow is right as it is:').

accept(D, Mine:bool) :->
    "A reason of the AI stays to be checked, unless it is accepted or changed"::
    get(D, arrow, Arrow),
    Arrow = a(A, B, Style),
    get(D, member, label, TI),
    get(TI, selection, V1), plain_text(V1, L0),
    normalize_space(string(Label), L0),
    get(D, member, why, E),
    get(E, contents, V2), plain_text(V2, T0),
    normalize_space(string(Text), T0),
    session_doc(Doc),
    (   arrow_why(Doc, A-B, Style, why(Old, _)) -> true ; Old = "" ),
    (   Mine == @off, Text == Old
    ->  Why = same
    ;   Why = why(Text, author)
    ),
    get(D, main_window, F),
    send(D, destroy),
    send(F, arrow_written, Arrow, Label, Why).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

:- pce_end_class(lc_arrow_dialog).

:- pce_begin_class(lc_ai_bar, dialog, "What the AI is doing, above the status line").

variable(target,  prolog := none, get, "Where the answer is, see answer_place/2").
variable(message, string*,        get, "What it says now; @nil if hidden").

initialise(D) :->
    send_super(D, initialise),
    send(D, name, ai_bar),
    send(D, gap, size(6, 3)),
    send(D, append, button(show, message(D?frame, show_answer))),
    send(D, append, button(stop, message(D?frame, stop_ai)), right),
    send(D, append, button(close, message(D, close)), right),
    send(D, append, label(text, ''), right).

tell(D, State:{working,ready,failed}, Text:char_array, Target:[prolog]) :->
    "Say it until the next question, or until it is closed"::
    send(D, slot, message, Text),
    (   Target == @default -> true ; send(D, slot, target, Target) ),
    forall(member(Name-When, [show-ready, stop-working]),
           ( get(D, member, Name, B),
             ( State == When -> send(B, active, @on) ; send(B, active, @off) ) )),
    get(D, member, close, C),
    ( State == working -> send(C, active, @off) ; send(C, active, @on) ),
    get(D, member, text, L),
    ( State == failed -> send(L, colour, '#b00000') ; send(L, colour, black) ),
    send(L, selection, Text),
    send(D, height_now, D?bounding_box?bottom_side+4).

close(D) :->
    send(D, slot, message, @nil),
    send(D, slot, target, none),
    send(D, height_now, 0).

height_now(D, H:int) :->
    get(D, tile, T),
    (   get(T, ideal_height, H)
    ->  true
    ;   send(T, ideal_height, H),
        get(T, root, Root),
        send(Root, compute),
        send(Root, layout)
    ).

:- pce_end_class(lc_ai_bar).


:- pce_begin_class(lc_table_dialog, dialog, "Rows and columns, or cells, of a table").

initialise(D, F:frame) :->
    send_super(D, initialise, 'Table'),
    new(_, partof_hyper(F, D, table_dialog, main_window)),
    send(D, transient_for, F),
    send(D, append, new(R, int_item(rows, 3, @default, 1, 100))),
    send(R, label, 'Rows, with the heading:'),
    send(D, append, new(C, int_item(columns, 3, @default, 1, 26))),
    send(C, label, 'Columns:'),
    send(D, append, label(hint, 'Or write or paste the cells here: a line for each row, \
with | or Tab between the cells.')),
    send(D, append, label(hint2, 'The cells of a spreadsheet can be pasted as they are. \
The first row is the heading.')),
    send(D, append, new(E, editor(@default, 70, 8))),
    send(E, name, cells),
    send(D, append, button(ok, message(D, accept))),
    send(D, append, button(cancel, message(D, destroy))),
    send(D, resize_message, @nil).

accept(D) :->
    get(D, member, cells, E),
    get(E, contents, V), plain_text(V, Cells),
    get(D, member, rows, RI),    get(RI, selection, Rows),
    get(D, member, columns, CI), get(CI, selection, Columns),
    integer(Rows), integer(Columns),
    table_text(Cells, Rows, Columns, Text),
    get(D, main_window, F),
    send(D, destroy),
    send(F, insert_table, Text).

main_window(D, F:frame) :<-
    get(D, hypered, main_window, F).

:- pce_end_class(lc_table_dialog).

plain_text(V0, Text) :-
    (   object(V0) -> get(V0, value, V) ; V = V0 ),
    text_to_string(V, Text).
