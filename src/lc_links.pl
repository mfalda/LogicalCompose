/*  LogicalCompose: the arrows written in the texts.

    In the text of idea X, @{supported by}{4} is an arrow from the fourth idea
    to X, with the label "supports": a text says how its idea is seen from the
    other end. The pairs supports / supported by are in the [arrows] section of
    the .ini. With the first word of a pair, @{supports}{4}, the arrow goes from
    X to the fourth idea. A label without a pair is the same at both ends, and
    the arrow comes to X; so does one without a label, @{}{4}.

    The numbers are those the user sees, that is places in the order of the
    text: whoever changes the order must call renumber_links/4. They are not
    LaTeX: without_links/2 takes them away. Other uses of "@" are left alone,
    @{} in a tabular too, because a link always has {label}{number}.

    It does not depend on XPCE. lc_session keeps arrows and links in step.
*/
:- module(lc_links,
          [ text_links/2,           % +Text, -Links
            link_text/3,            % +Word, +Number, -String
            link_codes/5,           % -Word, -Number, -Length, +Codes, -Rest
            without_links/2,        % +Text0, -Text
            doc_without_links/2,    % +Doc0, -Doc
            label_style/2,          % +Label, -Style
            links_to_arrows/5,      % +Id, +Text0, +Order, +Doc0, -Doc
            arrows_to_links/4,      % +Old, +Doc0, +Order, -Doc
            renumber_links/4,       % +Doc0, +Order0, +Order, -Doc
            draw_links/4,           % +Doc0, +Order, +Style, -Doc
            link_problems/3,        % +Doc, +Style, -Problems
            link_labels/1,          % -Labels
            link_ideas/5,           % +Doc, +Id, +Word, +Style, -Ideas
            passage_links/3         % +Passage0, -Passage, -Links
          ]).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(ugraphs)).
:- use_module(lc_model).
:- use_module(lc_config).

                /*******************************
                *             TEXT             *
                *******************************/

%!  text_links(+Text, -Links)
%   Links is a list of link(Word, Number), in the order of the text

text_links(Text, Links) :-
    (   has_link(Text)
    ->  split_string(Text, "\n", "", Lines),
        maplist(line_parts, Lines, Partss),
        append(Partss, Parts),
        include(is_link, Parts, Links)
    ;   Links = []
    ).

has_link(Text) :-
    once(sub_string(Text, _, _, _, "@{")).

is_link(link(_, _)).

%   A line as strings and links

line_parts(Line, Parts) :-
    string_codes(Line, Cs),
    parts(Cs, [], Parts).

parts([], Rev, Parts) :- piece(Rev, [], Parts).
parts([C|Cs], Rev, Parts) :-
    (   C == 0'@,
        link_codes(Word, N, _, [C|Cs], Rest)
    ->  piece(Rev, [link(Word, N)|Parts1], Parts),
        parts(Rest, [], Parts1)
    ;   parts(Cs, [C|Rev], Parts)
    ).

piece([], Parts, Parts) :- !.
piece(Rev, Parts, [S|Parts]) :-
    reverse(Rev, Cs),
    string_codes(S, Cs).

%!  link_codes(-Word, -Number, -Length, +Codes, -Rest) is semidet.
%   Codes start with a whole link, on one line

link_codes(Word, N, Len, [0'@, 0'{|Cs], Rest) :-
    in_braces(Cs, 0, Label, [0'{|Cs1]),
    digits(Cs1, Ds, [0'}|Rest]),
    Ds \== [],
    number_codes(N, Ds),
    string_codes(Word, Label),
    length(Label, L1), length(Ds, L2),
    Len is L1+L2+5.

in_braces([0'}|Cs], 0, [], Cs) :- !.
in_braces([C|Cs], Depth0, [C|Label], Rest) :-
    C \== 0'\n,
    (   C == 0'{ -> Depth is Depth0+1
    ;   C == 0'} -> Depth is Depth0-1
    ;   Depth = Depth0
    ),
    in_braces(Cs, Depth, Label, Rest).

digits([C|Cs], [C|Ds], Rest) :- code_type(C, digit), !, digits(Cs, Ds, Rest).
digits(Rest, [], Rest).

%!  link_text(+Word, +Number, -String) is semidet.
%   Fails for a label that could not be read back, with a brace of its own

link_text(Word, N, S) :-
    format(string(S), "@{~w}{~d}", [Word, N]),
    text_links(S, [link(Word, N)]).

%!  without_links(+Text0, -Text)
%
%   The blanks before a link go with it. A line with nothing else becomes a
%   "%", so that no paragraph starts there and LaTeX still counts the same
%   lines; at the end of the text it just goes.

without_links(Text0, Text) :-
    text_links(Text0, Links),
    maplist(cut, Links, Actions),
    act_on_links(Actions, "%", Text0, Text).

cut(_, cut).

doc_without_links(doc(Ns0, As, Ls), doc(Ns, As, Ls)) :-
    maplist(node_without_links, Ns0, Ns).

node_without_links(node(I, K, T, S0, X, Y), node(I, K, T, S, X, Y)) :-
    without_links(S0, S).

%!  passage_links(+Passage0, -Passage, -Links)
%   Links is a string, to be added after what takes the place of the passage

passage_links(Passage0, Passage, Links) :-
    without_links(Passage0, Passage),
    text_links(Passage0, Ls),
    findall(S, ( member(link(W, N), Ls), link_text(W, N, S0), string_concat(" ", S0, S) ), Ss),
    atomics_to_string(Ss, Links).

%   Actions has one for each link: same, cut or link(Word, Number). Empty takes
%   the place of a line left with nothing, unless it is none.

act_on_links(Actions, _, Text, Text) :-
    maplist(==(same), Actions),
    !.
act_on_links(Actions, Empty, Text0, Text) :-
    split_string(Text0, "\n", "", Lines0),
    foldl(act_on_line, Lines0, Lines1, Actions, _),
    drop_last(Lines1, Lines2),
    empty_lines(Lines2, Empty, Lines),
    atomics_to_string_nl(Lines, Text).

act_on_line(Line0, Line, Actions0, Actions) :-
    line_parts(Line0, Parts),
    act_on_parts(Parts, "", Actions0, Actions, Line1),
    (   Line1 \== Line0, normalize_space(string(""), Line1)
    ->  Line = nothing
    ;   Line = Line1
    ).

act_on_parts([], Line, Actions, Actions, Line).
act_on_parts([link(Word, N)|Parts], Line0, [Action|Actions0], Actions, Line) :-
    !,
    (   Action == cut
    ->  cut_end(Line0, Parts, Line1, Parts1)
    ;   ( Action == same -> W = Word, M = N ; Action = link(W, M) ),
        format(string(Line1), "~w@{~w}{~d}", [Line0, W, M]),
        Parts1 = Parts
    ),
    act_on_parts(Parts1, Line1, Actions0, Actions, Line).
act_on_parts([S|Parts], Line0, Actions0, Actions, Line) :-
    string_concat(Line0, S, Line1),
    act_on_parts(Parts, Line1, Actions0, Actions, Line).

%   "a @{x}{1}, b" becomes "a, b", but "a @{x}{1}b" stays "a b"

cut_end(Line0, Parts, Line, Parts1) :-
    trim_right(Line0, Trimmed),
    (   Trimmed == "", Parts = [S0|Ps], string(S0)      % at the start of the line
    ->  trim_left(S0, S), Parts1 = [S|Ps], Line = Line0
    ;   Parts1 = Parts,
        (   Trimmed \== Line0, Parts = [S|_], string(S),
            sub_string(S, 0, 1, _, C), \+ sub_string(" \t.,;:!?)", _, _, _, C)
        ->  string_concat(Trimmed, " ", Line)
        ;   Line = Trimmed
        )
    ).

trim_right(S0, S) :- string_codes(S0, Cs), reverse(Cs, R0), blanks_off(R0, R), reverse(R, Rs), string_codes(S, Rs).
trim_left(S0, S)  :- string_codes(S0, Cs), blanks_off(Cs, Rs), string_codes(S, Rs).

blanks_off([C|Cs], Rest) :- memberchk(C, ` \t\r\n`), !, blanks_off(Cs, Rest).
blanks_off(Cs, Cs).

drop_last(Lines0, Lines) :-
    (   append(Lines1, [nothing], Lines0) -> drop_last(Lines1, Lines) ; Lines = Lines0 ).

empty_lines([], _, []).
empty_lines([nothing|Ls0], Empty, Ls) :-
    !,
    ( Empty == none -> Ls = Ls1 ; Ls = [Empty|Ls1] ),
    empty_lines(Ls0, Empty, Ls1).
empty_lines([L|Ls0], Empty, [L|Ls]) :-
    empty_lines(Ls0, Empty, Ls).

atomics_to_string_nl(Lines, Text) :-
    atomic_list_concat(Lines, '\n', A),
    atom_string(A, Text).

%   A new link goes at the end of the text; on a line of its own if that is not
%   plain text, or if it ends with a comment

add_link(Kind, Text0, Link, Text) :-
    string_codes(Text0, Cs0),
    reverse(Cs0, Rev0),
    blanks_off(Rev0, Rev),
    reverse(Rev, Cs),
    string_codes(Text1, Cs),
    (   Text1 == ""
    ->  Text = Link
    ;   split_string(Text1, "\n", "", Lines),
        last(Lines, Last),
        (   Kind \== equation, \+ float_kind(Kind),
            \+ sub_string(Last, _, _, _, "%"),
            \+ sub_string(Last, _, _, _, "\\end{")
        ->  Sep = " "
        ;   Sep = "\n"
        ),
        atomics_to_string([Text1, Sep, Link], Text)
    ).

                /*******************************
                *            LABELS            *
                *******************************/

%!  label_style(+Label, -Style) is semidet.
%   The style in the .ini

label_style(Label, Style) :-
    arrow_labels(Pairs),
    member(L-Style, Pairs),
    same_label(L, Label),
    !.

same_label(A, B) :-
    string_lower(A, L),
    string_lower(B, L).

%   How a word in a text is read: in for an arrow that comes to its idea, out
%   for one that starts there

read_word(Word, in, Label) :-
    arrow_inverses(Pairs), member(Label-I, Pairs), same_label(I, Word), !.
read_word(Word, out, Label) :-
    arrow_inverses(Pairs), member(Label-_, Pairs), same_label(Label, Word), !.
read_word(Word, in, Word).

%   The word for a label. Fails if it would be read as something else

write_word(Dir, Label, Word) :-
    arrow_inverses(Pairs),
    (   member(L-I, Pairs), same_label(L, Label)
    ->  ( Dir == in -> Word = I ; Word = L )
    ;   Word = Label
    ),
    read_word(Word, Dir, Label1),
    same_label(Label, Label1),
    link_text(Word, 1, _).

                /*******************************
                *           DOCUMENT           *
                *******************************/

%   Code is code(X, K, Dir, N, A, B, Label): the K-th link in the text of X. A or
%   B is none if there is no idea with number N.

doc_codes(Doc, Order, Codes) :-
    findall(Code, ( member(X, Order),
                    once(doc_node(Doc, X, node(_, _, _, Text, _, _))),
                    text_codes(X, Text, Order, Cs), member(Code, Cs) ), Codes).

text_codes(X, Text, Order, Codes) :-
    text_links(Text, Links),
    findall(code(X, K, Dir, N, A, B, Label),
            ( nth1(K, Links, link(Word, N)),
              ( nth1(N, Order, T) -> true ; T = none ),
              read_word(Word, Dir, Label),
              ( Dir == in -> A = T, B = X ; A = X, B = T ) ),
            Codes).

%   Each arrow is written once: Loose are the links without an arrow of their
%   own, Free the arrows without a link

compare_all(Doc, Order, Loose, Free) :-
    doc_codes(Doc, Order, Codes),
    Doc = doc(_, As, _),
    foldl(take_arrow, Codes, Looses, As, Free),
    append(Looses, Loose).

take_arrow(Code, Loose, As0, As) :-
    Code = code(_, _, _, _, A, B, Label),
    (   member(Arrow, As0), Arrow = arrow(A, B, _, L), same_label(L, Label)
    ->  selectchk(Arrow, As0, As), Loose = []
    ;   As = As0, Loose = [Code]
    ).

set_text(X, Text, Doc0, Doc) :-
    once(doc_node(Doc0, X, node(_, K, T, _, _, _))),
    update_node(Doc0, X, K, T, Text, Doc).

%   Change one link of an idea

change_link(X, K, Action, Doc0, Doc) :-
    once(doc_node(Doc0, X, node(_, _, _, Text0, _, _))),
    text_links(Text0, Links),
    findall(A, ( nth1(I, Links, _), ( I =:= K -> A = Action ; A = same ) ), Actions),
    act_on_links(Actions, none, Text0, Text),
    set_text(X, Text, Doc0, Doc).

%!  links_to_arrows(+Id, +Text0, +Order, +Doc0, -Doc)
%
%   The text of Id was Text0, and has other links now: delete the arrows of the
%   links that are gone, and give the new label to those that have another one.
%   New links are left to draw_links/4.

links_to_arrows(Id, Text0, Order, Doc0, Doc) :-
    once(doc_node(Doc0, Id, node(_, _, _, Text, _, _))),
    text_codes(Id, Text0, Order, Codes0),
    text_codes(Id, Text, Order, Codes),
    maplist(code_arrow, Codes0, Old),
    maplist(code_arrow, Codes, New),
    without(Old, New, Gone),
    without(New, Old, Added),
    foldl(gone_or_changed(Order), Gone, Added-Doc0, _-Doc).

code_arrow(code(_, _, _, _, A, B, Label), a(A, B, Label)).

without(L, [], L) :- !.
without(L0, [X|Xs], L) :-
    ( selectchk(X, L0, L1) -> true ; L1 = L0 ),
    without(L1, Xs, L).

gone_or_changed(Order, a(A, B, L0), Added0-Doc0, Added-Doc) :-
    Doc0 = doc(_, As, _),
    (   member(arrow(A, B, Style, L), As), same_label(L, L0)
    ->  (   selectchk(a(A, B, L1), Added0, Added1)
        ->  Added = Added1,
            relabel_arrow(Doc0, A-B, Style, L1, Doc)
        ;   Added = Added0,
            (   written(Doc0, Order, A, B, L0, _)
            ->  Doc = Doc0                  % also written elsewhere
            ;   delete_arrow(Doc0, A-B, Style, Doc)
            )
        )
    ;   Added = Added0, Doc = Doc0
    ).

relabel_arrow(Doc0, E, Style0, Label, Doc) :-
    (   label_style(Label, Style),
        change_arrow(Doc0, E, Style0, Style, Label, ok(Doc))
    ->  true
    ;   change_arrow(Doc0, E, Style0, Style0, Label, ok(Doc))
    ).

%!  arrows_to_links(+Old, +Doc0, +Order, -Doc)
%
%   The arrows of the document were those of Old, and something else than a text
%   has changed them: write the new ones at the end of the text they go to, and
%   change or delete the links of the others. An arrow that had no link stays
%   without.

arrows_to_links(doc(_, As0, _), Doc0, Order, Doc) :-
    Doc0 = doc(_, As, _),
    (   As0 == As
    ->  Doc = Doc0
    ;   findall(A-B, ( member(L, [As0, As]), member(arrow(A, B, _, _), L) ), Es0),
        sort(Es0, Es),
        foldl(ends_to_links(As0, As, Order), Es, Doc0, Doc)
    ).

ends_to_links(As0, As, Order, A-B, Doc0, Doc) :-
    findall(L, member(arrow(A, B, _, L), As0), Old),
    findall(L, member(arrow(A, B, _, L), As), New),
    without(Old, New, Gone),
    without(New, Old, Added),
    (   ( Gone == [], Added == [] ; \+ both(Doc0, A, B) )
    ->  Doc = Doc0
    ;   foldl(change_or_cut(A, B, Order), Gone, Added-Doc0, Added1-Doc1),
        foldl(write_link(A, B, Order), Added1, Doc1, Doc)
    ).

both(Doc, A, B) :-
    once(doc_node(Doc, A, _)),
    once(doc_node(Doc, B, _)).

change_or_cut(A, B, Order, L0, Added0-Doc0, Added-Doc) :-
    ( Added0 = [L1|Added] -> true ; Added = [], L1 = none ),
    (   written(Doc0, Order, A, B, L0, code(X, K, Dir, N, _, _, _))
    ->  (   L1 \== none, write_word(Dir, L1, Word)
        ->  change_link(X, K, link(Word, N), Doc0, Doc1)
        ;   change_link(X, K, cut, Doc0, Doc2),
            (   L1 \== none
            ->  write_link(A, B, Order, L1, Doc2, Doc1)
            ;   Doc1 = Doc2
            )
        ),
        cut_others(A, B, Order, L0, Doc1, Doc)
    ;   Doc = Doc0
    ).

written(Doc, Order, A, B, Label, Code) :-
    doc_codes(Doc, Order, Codes),
    Code = code(_, _, _, _, A, B, L),
    member(Code, Codes),
    same_label(L, Label),
    !.

%   The same arrow may be written twice: the link that is left would draw it again

cut_others(A, B, Order, Label, Doc0, Doc) :-
    Doc0 = doc(_, As, _),
    (   \+ ( member(arrow(A, B, _, L), As), same_label(L, Label) ),
        written(Doc0, Order, A, B, Label, code(X, K, _, _, _, _, _))
    ->  change_link(X, K, cut, Doc0, Doc1),
        cut_others(A, B, Order, Label, Doc1, Doc)
    ;   Doc = Doc0
    ).

write_link(A, B, Order, Label, Doc0, Doc) :-
    compare_all(Doc0, Order, _, Free),
    (   member(arrow(A, B, _, L), Free), L == Label,    % not written yet
        nth1(N, Order, A),
        write_word(in, Label, Word)
    ->  link_text(Word, N, Link),
        once(doc_node(Doc0, B, node(_, Kind, _, Text0, _, _))),
        add_link(Kind, Text0, Link, Text),
        set_text(B, Text, Doc0, Doc)
    ;   Doc = Doc0
    ).

%!  renumber_links(+Doc0, +Order0, +Order, -Doc)
%   The numbers in the texts are those of Order0: write those of Order. The
%   links to ideas that are no longer there are deleted.

renumber_links(Doc, Order, Order, Doc) :- !.
renumber_links(doc(Ns0, As, Ls), Order0, Order, doc(Ns, As, Ls)) :-
    maplist(renumber_node(Order0, Order), Ns0, Ns).

renumber_node(Order0, Order, node(I, K, T, S0, X, Y), node(I, K, T, S, X, Y)) :-
    text_links(S0, Links),
    maplist(renumber(Order0, Order), Links, Actions),
    act_on_links(Actions, none, S0, S).

renumber(Order0, Order, link(Word, N0), Action) :-
    (   \+ nth1(N0, Order0, _) -> Action = same
    ;   nth1(N0, Order0, Id), nth1(N, Order, Id)
    ->  ( N =:= N0 -> Action = same ; Action = link(Word, N) )
    ;   Action = cut
    ).

%!  draw_links(+Doc0, +Order, +Style, -Doc)
%
%   Draw the arrows of the links that have none, if possible. Style is for the
%   labels that are not in the .ini. An arrow that was there without a link
%   takes the label of the link, or gives it its own. The order of the text may
%   change: the numbers are still those of Order.

draw_links(Doc0, Order, Style, Doc) :-
    compare_all(Doc0, Order, Loose, Free),
    foldl(draw_link(Style), Loose, Doc0-Free, Doc-_).

draw_link(Style0, code(X, K, Dir, N, A, B, Label), Doc0-Free0, Doc-Free) :-
    A \== none, B \== none, A \== B,
    style_for(Label, Style0, Style),
    (   Label == "",
        member(Arrow, Free0), Arrow = arrow(A, B, _, L), L \== "",
        write_word(Dir, L, Word)
    ->  selectchk(Arrow, Free0, Free),
        change_link(X, K, link(Word, N), Doc0, Doc)
    ;   member(Arrow, Free0), Arrow = arrow(A, B, S, L), ( L == "" ; S == Style )
    ->  selectchk(Arrow, Free0, Free),
        relabel_arrow(Doc0, A-B, S, Label, Doc)
    ;   Free = Free0,
        add_arrow(Doc0, arrow(A, B, Style, Label), ok(Doc))
    ),
    !.
draw_link(_, _, State, State).

style_for(Label, Style0, Style) :-
    ( label_style(Label, Style1) -> Style = Style1 ; Style = Style0 ).

%!  link_problems(+Doc, +Style, -Problems)
%   A list of Id-Message for the links that cannot have an arrow

link_problems(Doc, Style, Problems) :-
    (   Doc = doc(Ns, _, _), member(node(_, _, _, Text, _, _), Ns), has_link(Text)
    ->  doc_order(Doc, Order),
        compare_all(Doc, Order, Loose, _),
        convlist(link_problem(Doc, Style), Loose, Problems)
    ;   Problems = []
    ).

link_problem(Doc, Style0, code(X, K, _, N, A, B, Label), X-Msg) :-
    once(doc_node(Doc, X, node(_, _, _, Text, _, _))),
    text_links(Text, Links),
    nth1(K, Links, link(Word, N)),
    link_text(Word, N, S),
    style_for(Label, Style0, Style),
    Doc = doc(_, As, _),
    (   ( A == none ; B == none )
    ->  Why = "there is no idea with this number"
    ;   A == B
    ->  Why = "it is the number of this same idea"
    ;   member(arrow(A, B, _, L), As), same_label(L, Label)
    ->  Why = "the same arrow is already written once"
    ;   add_arrow(Doc, arrow(A, B, Style, Label), Result),
        (   Result = cycle(_) -> Why = "the arrow would close a cycle"
        ;   Result == exists,
            Why = "there is already another arrow between these ideas"
        )
    ),
    format(string(Msg), "No arrow for ~w: ~w", [S, Why]).

                /*******************************
                *        WHILE TYPING          *
                *******************************/

%!  link_labels(-Labels)
%   What to write in the first braces: label(Word, Label, Style), in the order
%   of the .ini. Word is the inverse of Label, or the same.

link_labels(Labels) :-
    arrow_labels(Styles),
    arrow_inverses(Inverses),
    findall(label(Word, Label, Style),
            ( member(Label-Style, Styles),
              ( memberchk(Label-Inverse, Inverses) -> Word = Inverse ; Word = Label ) ),
            Labels).

%!  link_ideas(+Doc, +Id, +Word, +Style, -Ideas)
%
%   What to write in the second braces: idea(Number, Other, Note) for each of the
%   other ideas. Note is cycle if the arrow would close one, linked if there is
%   an arrow already, or none.

link_ideas(Doc, Id, Word, Style0, Ideas) :-
    doc_order(Doc, Order),
    read_word(Word, Dir, Label),
    style_for(Label, Style0, Style),
    doc_edges(Doc, Es0),
    ( Dir == in -> Es = Es0 ; maplist(turned, Es0, Es) ),
    vertices_edges_to_ugraph([Id], Es, G),
    ( Style == solid -> reachable(Id, G, After) ; After = [] ),
    Doc = doc(_, As, _),
    findall(idea(N, Other, Note),
            ( nth1(N, Order, Other), Other \== Id,
              (   memberchk(Other, After) -> Note = cycle
              ;   ( member(arrow(Other, Id, _, _), As) ; member(arrow(Id, Other, _, _), As) )
              ->  Note = linked
              ;   Note = none
              ) ),
            Ideas).

turned(A-B, B-A).
