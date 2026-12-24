/*  LogicalCompose: which idea refers to a figure, table or formula of another.

    The "ref" arrows are computed from the text (\ref here, \label there) and
    never stored: the text is the only source, so they cannot be out of date.
    An arrow drawn to an idea with a figure or a table writes the \ref, and
    the \label if there is none.
*/
:- module(lc_refs,
          [ doc_refs/3,             % +Doc, -Refs, -Problems
            missing_ref/5,          % +Doc, +A-B, -From, -To, -Targets
            add_ref/6               % +Doc, +From, +To, +Target, -Texts, -Label
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(porter_stem)).        % unaccent_atom/2
:- use_module(lc_model).
:- use_module(lc_bib).

%!  doc_refs(+Doc, -Refs, -Problems)
%
%   Refs is an ordered list of ref(From, To, Labels), at most one for each
%   pair of different ideas. Problems is a list, in text order, of
%   undefined(Id, Label) and duplicate(Id, Label), where Id defines Label
%   again.

doc_refs(Doc, Refs, Problems) :-
    doc_order(Doc, Ids),
    findall(Id-Use,
            ( member(Id, Ids),
              doc_node(Doc, Id, node(_, _, Title, Text, _, _)),
              member(S, [Title, Text]),
              command_arguments(S, ref_or_label, Pairs),
              member(Name-Label, Pairs),
              (   Name == "label" -> Use = label(Label) ; Use = ref(Label) ) ),
            Uses),
    findall(L-Id, member(Id-label(L), Uses), Defs),
    findall((A-B)-L,
            ( member(A-ref(L), Uses), memberchk(L-B, Defs), A \== B ),
            Links0),
    sort(Links0, Links),
    group_pairs_by_key(Links, Groups),
    maplist(group_ref, Groups, Refs),
    findall(P, problem(Uses, Defs, P), Problems0),
    list_to_set(Problems0, Problems).

group_ref((A-B)-Ls, ref(A, B, Ls)).

problem(Uses, Defs, undefined(Id, L)) :-
    member(Id-ref(L), Uses),
    \+ memberchk(L-_, Defs).
problem(_, Defs, duplicate(Id, L)) :-
    append(Before, [L-Id|_], Defs),
    memberchk(L-_, Before).

ref_or_label("label").
ref_or_label("ref").
ref_or_label("eqref").
ref_or_label("pageref").
ref_or_label("autoref").
ref_or_label("nameref").
ref_or_label("vref").
ref_or_label("cref").                       % also \Cref: names are in lower case


                /*******************************
                *         WRITE A REF          *
                *******************************/

%!  missing_ref(+Doc, +Arrow, -From, -To, -Targets) is semidet.
%
%   Arrow A-B links an idea with figures or tables, To, and another one, From,
%   whose text refers to none of them. If both have some, the arrow starts
%   from the one that refers. Targets is a list of label(Label) and
%   unlabelled(Prefix, Position, Caption): a \label can be written at
%   Position, and Caption tells whether it follows a \caption.

missing_ref(Doc, A-B, From, To, Targets) :-
    (   node_targets(Doc, B, Targets)
    ->  From = A, To = B
    ;   node_targets(Doc, A, Targets),
        From = B, To = A
    ),
    doc_refs(Doc, Refs, _),
    \+ ( member(ref(From, To, Ls), Refs),
         member(label(L), Targets),
         memberchk(L, Ls) ).

node_targets(Doc, Id, Targets) :-
    doc_node(Doc, Id, node(_, _, _, Text, _, _)),
    findall(T, float_target(Text, T), Targets0),
    sort(0, @>=, Targets0, Targets1),       % label(_) before unlabelled(_,_,_)
    reverse(Targets1, Targets),
    Targets \== [].

float_target(Text, Target) :-
    mask_comments(Text, Code),
    float(Env, Prefix),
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
        Target = unlabelled(Prefix, Pos, true)
    ;   Pos is B+Len,
        Target = unlabelled(Prefix, Pos, false)
    ).

float(figure,    fig).
float('figure*', fig).
float(table,     tab).
float('table*',  tab).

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
    ;   Target = unlabelled(Prefix, Pos, _),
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
    format(string(S), "~s~s\\ref{~w}", [S0, Space, Label]).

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
    Doc = doc(Ns, _),
    findall(L, ( member(node(_, _, T, X, _, _), Ns), member(U, [T, X]),
                 command_arguments(U, ==("label"), Ps), member(_-L, Ps) ), Used),
    between(1, inf, N),
    (   N =:= 1
    ->  format(string(Label), "~w:~w", [Prefix, Name])
    ;   format(string(Label), "~w:~w-~d", [Prefix, Name, N])
    ),
    \+ memberchk(Label, Used),
    !.

label_code(C, C) :- C < 128, code_type(C, alnum), !.
label_code(_, 0'\s).
