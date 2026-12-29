/*  LogicalCompose: which idea refers to a figure, table or formula of another.

    The "ref" arrows are computed from the text (\ref here, \label there) and
    never stored: the text is the only source, so they cannot be out of date.
    An arrow drawn to an idea with a figure or a table writes the \ref, and
    the \label if there is none.

    An idea of kind figure or table has one \label, made from its title and
    kept in the document. The title may change it only while nothing refers to
    it. Sections and subsections have one as well, exported only when used.
*/
:- module(lc_refs,
          [ doc_refs/3,             % +Doc, -Refs, -Problems
            missing_ref/5,          % +Doc, +A-B, -From, -To, -Targets
            add_ref/6,              % +Doc, +From, +To, +Target, -Texts, -Label
            node_float/4,           % +Doc, +Id, -Kind, -Label
            has_float/1,            % +LaTeX
            node_equation/3,        % +Doc, +Id, -Label
            node_name/3,            % +Doc, +Id, -Name
            relabel/3,              % +Doc0, +Id, -Doc
            complete_labels/2,      % +Doc0, -Doc
            label_users/3,          % +Doc, +Label, -Ids
            own_label/3,            % +Doc, +Id, -Label
            ref_command/1,          % +Name, in lower case
            ref_targets/2,          % +Doc, -Targets
            mask_comments/2,        % +LaTeX, -Code
            command_file/4          % +Code, +Command, -Start, -Length
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(porter_stem)).        % unaccent_atom/2
:- use_module(lc_model).
:- use_module(lc_bib).
:- use_module(lc_config).

%!  doc_refs(+Doc, -Refs, -Problems)
%
%   Refs is an ordered list of ref(From, To, Labels), at most one for each
%   pair of different ideas. Problems is a list, in text order, of
%   undefined(Id, Label), duplicate(Id, Label), where Id defines Label again,
%   and early(Id, Label): written in the text of a figure, above its caption,
%   Label would give the number of something else.

doc_refs(Doc, Refs, Problems) :-
    doc_order(Doc, Ids),
    findall(Id-Use,
            ( member(Id, Ids),
              (   own_label(Doc, Id, Label), Use = label(Label)
              ;   text_use(Doc, Id, Use)
              ) ),
            Uses),
    findall(L-Id, member(Id-label(L), Uses), Defs),
    findall((A-B)-L,
            ( member(A-ref(L), Uses), memberchk(L-B, Defs), A \== B ),
            Links0),
    sort(Links0, Links),
    group_pairs_by_key(Links, Groups),
    maplist(group_ref, Groups, Refs),
    findall(P, ( problem(Uses, Defs, P) ; early_label(Doc, Ids, P) ), Problems0),
    list_to_set(Problems0, Problems).

%   Use is ref(Label) or label(Label), as written by the user

text_use(Doc, Id, Use) :-
    doc_node(Doc, Id, node(_, _, Title, Text, _, _)),
    member(S, [Title, Text]),
    command_arguments(S, ref_or_label, Pairs),
    member(Name-Label, Pairs),
    (   Name == "label" -> Use = label(Label) ; Use = ref(Label) ).

early_label(Doc, Ids, early(Id, Label)) :-
    member(Id, Ids),
    node_float(Doc, Id, figure, _),
    doc_node(Doc, Id, node(_, _, _, Text, _, _)),
    \+ ( mask_comments(Text, Code), sub_string(Code, _, _, _, "\\caption") ),
    command_arguments(Text, ==("label"), [_-Label|_]).

group_ref((A-B)-Ls, ref(A, B, Ls)).

problem(Uses, Defs, undefined(Id, L)) :-
    member(Id-ref(L), Uses),
    \+ memberchk(L-_, Defs).
problem(_, Defs, duplicate(Id, L)) :-
    append(Before, [L-Id|_], Defs),
    memberchk(L-_, Before).

ref_or_label("label").
ref_or_label(Name) :- ref_command(Name).

ref_command("ref").
ref_command("eqref").
ref_command("pageref").
ref_command("autoref").
ref_command("nameref").
ref_command("vref").
ref_command("cref").                       % also \Cref: names are in lower case


                /*******************************
                *      FIGURES AND TABLES      *
                *******************************/

%!  node_float(+Doc, +Id, -Kind, -Label) is semidet.
%
%   Id is a figure or a table, to be written with an environment, a caption
%   and Label. Fails if its text already contains an environment of this
%   sort: they cannot be nested, so the text is left as it is.

node_float(Doc, Id, Kind, Label) :-
    doc_node(Doc, Id, node(_, Kind, _, Text, _, _)),
    float_kind(Kind),
    \+ has_float(Text),
    doc_label(Doc, Id, Label),
    !.

has_float(Text) :-
    mask_comments(Text, Code),
    float_environment(Env),
    format(string(Begin), "\\begin{~w}", [Env]),
    sub_string(Code, _, _, _, Begin),
    !.

float_environment(Env) :- float(Env, _).
float_environment(wrapfigure).
float_environment(wraptable).
float_environment(sidewaysfigure).
float_environment(sidewaystable).
float_environment(longtable).

%!  node_equation(+Doc, +Id, -Label) is semidet.
%
%   Id is an equation, to be written with an environment and Label. Label is
%   "" if its text has a \label already: there can be only one. Fails if the
%   text has its own $$...$$, \[...\] or environment: it is left as it is.

node_equation(Doc, Id, Label) :-
    doc_node(Doc, Id, node(_, equation, _, Text, _, _)),
    \+ has_display(Text),
    (   command_arguments(Text, ==("label"), [_|_])
    ->  Label = ""
    ;   doc_label(Doc, Id, Label)
    ),
    !.

has_display(Text) :-
    mask_comments(Text, Code),
    (   split_string(Code, "", " \t\r\n", [Maths]),
        member(Start, ["$", "\\[", "\\("]),       % "\\[" later may be a line break
        string_concat(Start, _, Maths)
    ;   display_environment(Env),
        member(Star, ["", "*"]),
        format(string(Begin), "\\begin{~w~w}", [Env, Star]),
        sub_string(Code, _, _, _, Begin)
    ),
    !.

display_environment(equation).
display_environment(align).
display_environment(alignat).
display_environment(flalign).
display_environment(gather).
display_environment(multline).
display_environment(eqnarray).
display_environment(displaymath).
display_environment(math).

%!  own_label(+Doc, +Id, -Label) is semidet.
%   The \label that the export writes for the title of Id

own_label(Doc, Id, Label) :-
    doc_node(Doc, Id, node(_, Kind, _, _, _, _)),
    (   float_kind(Kind)
    ->  node_float(Doc, Id, _, Label)
    ;   Kind == equation
    ->  node_equation(Doc, Id, Label),
        Label \== ""
    ;   label_prefix(Kind, _),
        \+ ( Kind == subsection, in_abstract(Doc, Id) ),    % it has no number
        doc_label(Doc, Id, Label)
    ),
    !.

%   Used for new labels only: the program never looks at the prefix of a label

label_prefix(subsection, Prefix) :-
    !,
    label_prefix(section, Prefix).
label_prefix(Kind, Prefix) :-
    ( memberchk(Kind, [section, equation]) ; float_kind(Kind) ),
    !,
    config(labels, Kind, Prefix).

%!  node_name(+Doc, +Id, -Name)
%   What the graph shows: the label of a figure, a table or an equation, and
%   the title of any other idea. A caption may be long, and the title of an
%   equation is not printed. If the text has an environment of its own, the
%   label is the first one written there, if any.

node_name(Doc, Id, Name) :-
    doc_node(Doc, Id, node(_, Kind, Title, _, _, _)),
    (   ( Kind == equation ; float_kind(Kind) ),
        (   own_label(Doc, Id, Label)
        ->  true
        ;   once(text_use(Doc, Id, label(Label)))
        )
    ->  Name = Label
    ;   Name = Title
    ),
    !.

%!  ref_targets(+Doc, -Targets)
%   What a \ref can name, in text order: target(Label, What, Title). What is
%   the kind of the idea, or label for a \label written in the text of one.

ref_targets(Doc, Targets) :-
    doc_order(Doc, Ids),
    findall(target(Label, What, Title),
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, Kind, Title, _, _, _)),
              (   own_label(Doc, Id, Label), What = Kind
              ;   text_use(Doc, Id, label(Label)), What = label
              ) ),
            Targets).

%!  label_users(+Doc, +Label, -Ids)
%   The ideas that refer to Label, in text order

label_users(Doc, Label, Users) :-
    doc_order(Doc, Ids),
    findall(Id, ( member(Id, Ids), once(text_use(Doc, Id, ref(Label))) ), Users).

%!  relabel(+Doc0, +Id, -Doc)
%   To be called when the kind or the title of Id has changed. A label that
%   is in use stays, also while Id has a kind without labels.

relabel(Doc, Id, Doc) :-
    doc_label(Doc, Id, Label),
    label_users(Doc, Label, [_|_]),
    !.
relabel(Doc0, Id, Doc) :-
    set_label(Doc0, Id, "", Doc1),
    doc_node(Doc1, Id, node(_, Kind, Title, _, _, _)),
    (   label_prefix(Kind, Prefix)
    ->  new_label(Doc1, Prefix, Title, Label),
        set_label(Doc1, Id, Label, Doc)
    ;   Doc = Doc1
    ).

%!  complete_labels(+Doc0, -Doc)
%   For a file edited by hand: a label for the ideas that should have one

complete_labels(Doc0, Doc) :-
    doc_order(Doc0, Ids),
    foldl(complete_label, Ids, Doc0, Doc).

complete_label(Id, Doc0, Doc) :-
    (   doc_node(Doc0, Id, node(_, Kind, _, _, _, _)),
        label_prefix(Kind, _),
        \+ doc_label(Doc0, Id, _)
    ->  relabel(Doc0, Id, Doc)
    ;   Doc = Doc0
    ).


                /*******************************
                *         WRITE A REF          *
                *******************************/

%!  missing_ref(+Doc, +Arrow, -From, -To, -Targets) is semidet.
%
%   Arrow A-B links an idea with figures or tables, or an equation, To, and
%   another one, From, whose text refers to none of them. If both have some,
%   the arrow starts from the one that refers. Nothing is written in an idea
%   of kind figure, table or equation: its text is not a sentence. Targets is a
%   list of label(Label) and unlabelled(Kind, Position, Caption): a \label can
%   be written at Position, and Caption tells whether it follows a \caption.

missing_ref(Doc, A-B, From, To, Targets) :-
    (   From = A, To = B
    ;   From = B, To = A
    ),
    \+ node_float(Doc, From, _, _),
    \+ doc_node(Doc, From, node(_, equation, _, _, _, _)),
    node_targets(Doc, To, Targets),
    !,
    doc_refs(Doc, Refs, _),
    \+ ( member(ref(From, To, Ls), Refs),
         member(label(L), Targets),
         memberchk(L, Ls) ).

node_targets(Doc, Id, [label(Label)]) :-
    node_float(Doc, Id, _, Label),
    !.
node_targets(Doc, Id, Targets) :-
    doc_node(Doc, Id, node(_, equation, _, _, _, _)),
    !,
    findall(label(L), ( own_label(Doc, Id, L) ; text_use(Doc, Id, label(L)) ), Targets),
    Targets \== [].
node_targets(Doc, Id, Targets) :-
    doc_node(Doc, Id, node(_, _, _, Text, _, _)),
    findall(T, float_target(Text, T), Targets0),
    sort(0, @>=, Targets0, Targets1),       % label(_) before unlabelled(_,_,_)
    reverse(Targets1, Targets),
    Targets \== [].

float_target(Text, Target) :-
    mask_comments(Text, Code),
    float(Env, Kind),
    format(string(Begin), "\\begin{~w}", [Env]),
    format(string(End), "\\end{~w}", [Env]),
    sub_string(Code, B, _, _, Begin),
    sub_string(Code, B, _, 0, FromB),
    once(sub_string(FromB, Len, _, _, End)),
    sub_string(FromB, 0, Len, _, Float),
    command_arguments(Float, ==("label"), Pairs),
    (   Pairs \== []
    ->  member(_-L, Pairs),
        Target = label(L)
    ;   after_caption(Float, N)
    ->  Pos is B+N,
        Target = unlabelled(Kind, Pos, true)
    ;   Pos is B+Len,
        Target = unlabelled(Kind, Pos, false)
    ).

%   Environment and kind

float(figure,    figure).
float('figure*', figure).
float(table,     table).
float('table*',  table).

%   Same length as the text, so that positions are the same in both

mask_comments(Text, Code) :-
    string_codes(Text, Cs0),
    mask(Cs0, Cs),
    string_codes(Code, Cs).

mask([], []).
mask([0'\\,C|T0], [0'\\,C|T]) :- !, mask(T0, T).
mask([0'%|T0], [0'\s|T]) :- !, mask_line(T0, T).
mask([C|T0], [C|T]) :- mask(T0, T).

mask_line([], []).
mask_line([0'\n|T0], [0'\n|T]) :- !, mask(T0, T).
mask_line([_|T0], [0'\s|T]) :- mask_line(T0, T).

%!  command_file(+Code, +Command, -Start, -Length) is nondet.
%   The argument in braces of a command such as \includegraphics, after its
%   options in brackets. Code comes from mask_comments/2.

command_file(Code, Command, Start, Length) :-
    sub_string(Code, _, _, A, Command),
    sub_string(Code, _, A, 0, Rest),
    string_codes(Rest, Cs),
    phrase(file_options, Cs, Cs1),
    phrase(balanced(1), Cs1, Cs2),
    length(Cs1, L1),
    length(Cs2, L2),
    string_length(Code, Total),
    Start is Total-L1,
    Length is L1-L2-1.

file_options --> "*", !, file_options.
file_options --> "[", !, to_bracket, file_options.
file_options --> "{", !.
file_options --> [C], { code_type(C, space) }, file_options.

%   N is the position after the closing brace of the first \caption

after_caption(Float, N) :-
    once(( sub_string(Float, B, _, A, "\\caption"),
           sub_string(Float, _, A, 0, Rest) )),
    string_codes(Rest, Cs),
    phrase(caption_argument, Cs, Tail),
    length(Tail, Left),
    string_length(Float, Total),
    N is Total-Left,
    N > B.

caption_argument --> "*", !, caption_argument.
caption_argument --> "[", !, to_bracket, caption_argument.
caption_argument --> "{", !, balanced(1).
caption_argument --> [C], { code_type(C, space) }, caption_argument.

to_bracket --> "]", !.
to_bracket --> "{", !, balanced(1), to_bracket.
to_bracket --> [_], to_bracket.

balanced(0) --> !, [].
balanced(D) --> "\\", !, [_], balanced(D).
balanced(D) --> "{", !, { D1 is D+1 }, balanced(D1).
balanced(D) --> "}", !, { D1 is D-1 }, balanced(D1).
balanced(D) --> [_], balanced(D).

%!  add_ref(+Doc, +From, +To, +Target, -Texts, -Label)
%   Texts is a list of Id-Text, the new texts of the ideas

add_ref(Doc, From, To, Target, Texts, Label) :-
    doc_node(Doc, From, node(_, _, _, S0, _, _)),
    (   Target = label(Label)
    ->  Texts = [From-S]
    ;   Target = unlabelled(Kind, Pos, _),
        label_prefix(Kind, Prefix),
        doc_node(Doc, To, node(_, _, Title, T0, _, _)),
        new_label(Doc, Prefix, Title, Label),
        sub_string(T0, 0, Pos, _, Before),
        sub_string(T0, Pos, _, 0, After),
        (   Target = unlabelled(_, _, true)
        ->  format(string(T), "~s\n\\label{~w}~s", [Before, Label, After])
        ;   format(string(T), "~s\\label{~w}\n~s", [Before, Label, After])
        ),
        Texts = [From-S, To-T]
    ),
    (   ( S0 == "" ; sub_string(S0, _, 1, 0, Last), char_type(Last, space) )
    ->  Space = ""
    ;   last_line_has_comment(S0)
    ->  Space = "\n"
    ;   Space = " "
    ),
    (   doc_node(Doc, To, node(_, equation, _, _, _, _)) -> Ref = eqref ; Ref = ref ),
    format(string(S), "~s~s\\~w{~w}", [S0, Space, Ref, Label]).

last_line_has_comment(S) :-
    split_string(S, "\n", "", Lines),
    last(Lines, Line),
    mask_comments(Line, Code),
    Code \== Line.

%   fig:the-title, or fig:the-title-2 if that label exists

new_label(Doc, Prefix, Title, Label) :-
    atom_string(A0, Title),
    unaccent_atom(A0, A1),
    downcase_atom(A1, A),
    atom_codes(A, Cs0),
    maplist(label_code, Cs0, Cs),
    string_codes(S, Cs),
    split_string(S, " ", " ", Ws0),
    exclude(==(""), Ws0, Ws1),
    (   Ws1 = [W1,W2,W3,W4|_] -> Ws = [W1,W2,W3,W4] ; Ws = Ws1 ),
    (   Ws == [] -> Name = Prefix ; atomic_list_concat(Ws, '-', Name) ),
    findall(L, ( doc_label(Doc, _, L)
               ; doc_node(Doc, Id, _), text_use(Doc, Id, label(L)) ), Used),
    between(1, inf, N),
    (   N =:= 1
    ->  format(string(Label), "~w:~w", [Prefix, Name])
    ;   format(string(Label), "~w:~w-~d", [Prefix, Name, N])
    ),
    \+ memberchk(Label, Used),
    !.

label_code(C, C) :- C < 128, code_type(C, alnum), !.
label_code(_, 0'\s).
