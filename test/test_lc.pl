/*  Tests of the core and of the export.  swipl -g run_tests -t halt test/test_lc.pl  */
:- encoding(utf8).
:- use_module(library(plunit)).
:- use_module('../src/lc_paths').
:- use_module(library(yall)).
:- use_module(library(random)).
:- use_module(library(filesex)).
:- use_module(library(process)).
:- use_module('../src/lc_model').
:- use_module('../src/lc_latex').
:- use_module('../src/lc_refs').
:- use_module('../src/lc_syntax').
:- use_module('../src/lc_session').
:- use_module('../src/lc_layout').
:- use_module('../src/lc_bib').
:- use_module('../src/lc_config').
:- use_module('../src/lc_complete').
:- use_module('../src/lc_insert').
:- use_module('../src/lc_synctex').
:- use_module('../src/lc_package').
:- use_module('../src/lc_recent').
:- use_module('../src/lc_ai').
:- use_module('../src/lc_article').
:- use_module('../src/lc_variables').
:- use_module('../src/lc_code').
:- use_module('../src/lc_links').
:- use_module('../src/lc_render').
:- use_module('../src/lc_problems').
:- use_module('../src/lc_turtle').
:- use_module(library(zip)).
:- use_module(library(readutil)).
:- use_module(library(broadcast)).

% A(1) above B(2) above C(3), no edges
base(D) :-
    empty_doc(D0),
    add_node(D0, section, "A", 10-10, D1, 1),
    add_node(D1, text, "B", 10-100, D2, 2),
    add_node(D2, text, "C", 10-200, D, 3).

linked(D) :-
    base(D0),
    add_edge(D0, 1-2, ok(D1)),
    add_edge(D1, 2-3, ok(D)).

% check independent of the module: every A appears before B
respects(Order, Es) :-
    forall(member(A-B, Es),
           ( nth1(I, Order, A), nth1(J, Order, B), I < J )).

random_doc(N, M, D) :-
    empty_doc(D0),
    numlist(1, N, Is),
    foldl([_, A0, A]>>( random_between(0, 300, X), random_between(0, 300, Y),
                        add_node(A0, text, "t", X-Y, A, _) ), Is, D0, D1),
    numlist(1, M, Ks),
    foldl({N}/[_, A0, A]>>( random_between(1, N, P), random_between(1, N, Q),
                        ( P =\= Q, add_edge(A0, P-Q, ok(A1)) -> A = A1 ; A = A0 ) ),
          Ks, D1, D).

:- begin_tests(model).

test(visual_order, O == [1,2,3]) :- base(D), doc_order(D, O).
test(same_point) :-                         % the higher number has to come first
    D0 = doc([node(3,text,"C","",0,90), node(2,text,"B","",40,20), node(1,text,"A","",40,20)], [], []),
    add_edge(D0, 2-1, ok(D)), assertion(valid_doc(D)), doc_order(D, O), assertion(O == [2,1,3]),
    move_node(D, 3, 0-95, R), assertion(R = ok(_)),
    tmp_file_stream(File, S, [encoding(utf8), extension(lcp)]), close(S),
    call_cleanup(( save_doc(File, D), load_doc(File, D1) ), delete_file(File)),
    D = doc(Ns, _, _), D1 = doc(Ms, _, _), msort(Ns, Ss), msort(Ms, Ts), assertion(Ts == Ss),
    empty_doc(E), foldl([_,A,B]>>add_node(A, text, "t", 5-5, B, _), [1,2,3,4], E, D2),
    foldl([P,A,B]>>add_edge(A, P, ok(B)), [4-3, 3-2, 2-1], D2, D3),
    assertion(valid_doc(D3)), doc_order(D3, O3), assertion(O3 == [4,3,2,1]).
test(no_positions, O == [2,1]) :-           % a file written by hand
    tmp_file_stream(File, S, [encoding(utf8), extension(lcp)]),
    format(S, 'node(1,text,"A").~nnode(2,text,"B").~narrow(2,1,solid,"").~n', []), close(S),
    call_cleanup(load_doc(File, D), delete_file(File)), doc_order(D, O).
test(free_move, O == [3,1,2]) :-
    base(D), move_node(D, 3, 10-0, ok(D1)), doc_order(D1, O).
test(order_is_determined, fail) :-      % [2,1,3] is valid, but not the one chosen
    base(D), doc_order(D, [2,1,3]).
test(forbidden_move, R == constraint(2-3)) :-
    linked(D), move_node(D, 3, 10-0, R).
test(cycle, R == cycle([1,2,3])) :-
    linked(D), add_edge(D, 3-1, R).
test(self_loop, R == cycle([1])) :-
    base(D), add_edge(D, 1-1, R).
test(duplicate, R == exists) :-
    linked(D), add_edge(D, 1-2, R).
test(upward_arrow, O == [2,3,1]) :-
    base(D), add_edge(D, 3-1, ok(D1)), doc_order(D1, O),
    assertion(valid_doc(D1)).
test(delete_node, Es == []) :-
    linked(D), delete_node(D, 2, doc(_, Es, _)).
test(invalid_document, fail) :-
    valid_doc(doc([node(1,text,"",  "", 0, 50), node(2,text,"","",0,10)], [1-2], [])).
test(save_and_reload, D1 == D) :-
    linked(D0), update_node(D0, 2, text, "Naïve 'café'", "line 1\n\\emph{déjà} \"x\"", D),
    tmp_file(lc, F), save_doc(F, D), load_doc(F, D1), delete_file(F).

% section 1 with texts 2 and 3, section 4 with text 5
sections(D) :-
    empty_doc(D0),
    foldl([K-Y, A0, A]>>add_node(A0, K, "t", 10-Y, A, _),
          [section-0, text-90, text-180, section-200, text-210], D0, D).

test(box_up, O == [1,3,2,4,5]) :-
    sections(D), move_in_order(D, 3, 2, ok(D1)), valid_doc(D1), doc_order(D1, O).
test(box_to_end, O == [1,3,4,5,2]) :-
    sections(D), move_in_order(D, 2, end, ok(D1)), doc_order(D1, O).
test(section_with_contents, O == [4,5,1,2,3]) :-
    sections(D), move_in_order(D, 4, 1, ok(D1)), doc_order(D1, O).
test(box_unmoved, D1 == D) :-
    sections(D), move_in_order(D, 1, 3, ok(D1)).
test(box_forbidden, R == constraint(2-3)) :-
    sections(D0), add_edge(D0, 2-3, ok(D)), move_in_order(D, 3, 2, R).
test(contents_forbidden, R == constraint(2-5)) :-   % the constraint is on a text of the section
    sections(D0), add_edge(D0, 2-5, ok(D)), move_in_order(D, 4, 1, R).
test(random_boxes) :-
    set_random(seed(20261224)),
    findall(R, ( between(1, 300, _), random_doc(12, 12, D), doc_edges(D, Es),
                 random_between(1, 12, Id), random_between(0, 12, B0),
                 ( B0 =:= 0 -> B = end ; B = B0 ),
                 move_in_order(D, Id, B, R0),
                 (   R0 = ok(D1)
                 ->  R = yes, assertion(valid_doc(D1)),
                     doc_order(D1, O), assertion(respects(O, Es)),
                     doc_order(D, O0),
                     (   B == end -> assertion(last(O, Id))
                     ;   B =\= Id, O \== O0 -> assertion(nextto(Id, B, O))
                     ;   true
                     )
                 ;   R = no, R0 = constraint(E), assertion(memberchk(E, Es))
                 ) ), Rs),
    length(Rs, L), assertion(L == 300),           % no silent failure
    assertion(memberchk(yes, Rs)), assertion(memberchk(no, Rs)).

test(random_moves) :-
    set_random(seed(20261224)),
    forall(between(1, 300, _),
           ( random_doc(12, 25, D), D = doc(Ns, _, _), doc_edges(D, Es),
             assertion(valid_doc(D)),
             doc_order(D, O),
             assertion(respects(O, Es)),
             random_between(1, 12, Id), random_between(0, 300, X),
             random_between(0, 300, Y),
             move_node(D, Id, X-Y, R),
             (   R = ok(D1)
             ->  doc_order(D1, O1), assertion(respects(O1, Es)),
                 assertion(valid_doc(D1))
             ;   R = constraint(E), assertion(memberchk(E, Es))
             ),
             length(Ns, L), assertion(L == 12) )).
% null control: a random order almost always violates the edges. If it passed,
% the "random_moves" test would prove nothing.
test(null_control) :-
    set_random(seed(20261224)),
    findall(x, ( between(1, 300, _), random_doc(12, 25, D), doc_edges(D, Es),
                 numlist(1, 12, L), random_permutation(L, P),
                 respects(P, Es) ), Xs),
    length(Xs, Lucky),
    assertion(Lucky < 15).

% files written before the program was translated into English
test(version_1_file, Ks == [text, subsection, section]) :-
    tmp_file(lc, F),
    setup_call_cleanup(
        open(F, write, O, [encoding(utf8)]),
        format(O, '% LogicalCompose 1~ndoc([node(3,testo,"t","",0,90),\
node(2,sottosezione,"u","",0,50),node(1,sezione,"s","",0,0)],[1-3]).~n', []),
        close(O)),
    load_doc(F, D), delete_file(F),
    assertion(valid_doc(D)),
    D = doc(Ns, _, _), findall(K, member(node(_,K,_,_,_,_), Ns), Ks).

:- end_tests(model).

:- begin_tests(synctex).

test(there_and_back, [ condition(absolute_file_name(path(synctex), _,
                           [access(execute), extensions(['', exe]), file_errors(fail)])),
                       setup(( tmp_file(lc, Dir), make_directory(Dir) )),
                       cleanup(delete_directory_and_contents(Dir)) ]) :-
    session_reset,
    session_do(add(section, "One", 0-0), ok(A)),
    session_do(add(text, "T", "First line.\n\nThird $x$.", 0-50), ok(B)),
    session_do(add(text, "U", "Other.", 0-90), ok(C)),
    session_doc(D),
    directory_file_path(Dir, 'a b.tex', Tex),
    export_tex(D, Tex),
    compile_tex(Tex, Dir, R, _), assertion(R = ok(_)),
    forall(member(Id-K, [A-0, B-1, B-3, C-1]),
           ( doc_node(D, Id, node(_, _, _, Text, _, _)),
             pdf_place(Dir, Id, Text, K, place(P, X, Y, W, H)),
             X1 is X+W/20, Y1 is Y+H/2,
             pdf_line(Dir, D, P, X1, Y1, Found),
             assertion(Found == line(Id, K)) )),
    assertion(\+ pdf_place(Dir, 99, "", 0, _)),       % null control
    pdf_place(Dir, B, "First line.\n\nThird $x$.", 3, Third),
    New = "New.\n\nNew.\n\nFirst line.\n\nThird $x$.",       % lines added since
    pdf_place(Dir, B, New, 7, Place), assertion(Place == Third),
    session_edit(B, text, "T", New), session_doc(D1),
    Third = place(P3, X3, Y3, W3, H3), X4 is X3+W3/20, Y4 is Y3+H3/2,
    pdf_line(Dir, D1, P3, X4, Y4, Found3), assertion(Found3 == line(B, 7)).

:- end_tests(synctex).

:- begin_tests(recent).

test(newest_first, [ setup(( retract(lc_recent:recent_list(Old)), tmp_file(lc, Tmp),
                             assertz(lc_recent:recent_list(Tmp)) )),
                     cleanup(( retractall(lc_recent:recent_list(_)),
                               assertz(lc_recent:recent_list(Old)),
                               catch(delete_file(Tmp), _, true) )) ]) :-
    recent_files(None), assertion(None == []),
    absolute_file_name('a è.lcp', A), absolute_file_name('b.lcp', B),
    add_recent(A), add_recent(B), add_recent(A),
    recent_files(L), assertion(L == [A, B]),
    forget_recent(A), recent_files(L1), assertion(L1 == [B]),
    forall(between(1, 12, I), ( atom_concat(f, I, F), add_recent(F) )),
    recent_files(L2), length(L2, N), assertion(N == 10).

:- end_tests(recent).

:- begin_tests(package).

put(Dir, Name, Text) :-
    directory_file_path(Dir, Name, File), file_directory_name(File, D),
    make_directory_path(D), write_file(File, Text).

test(moved_files, [ setup(( tmp_file(lc, Dir0), atom_concat(Dir0, ' è', Dir), make_directory(Dir) )),
                    cleanup(delete_directory_and_contents(Dir)) ]) :-
    put(Dir, 'p/img/in.png', "IN"), put(Dir, 'q/same.png', "Q"), put(Dir, 'r/same.png', "R"),
    put(Dir, 'q/refs.bib', "@misc{k, title={T}}"), put(Dir, 'p/j.cls', "CLS"),
    directory_file_path(Dir, 'q/same.png', Q), directory_file_path(Dir, 'r/same.png', R),
    directory_file_path(Dir, 'q/refs.bib', Bib), directory_file_path(Dir, 'p/a.lcp', Lcp),
    session_reset, session_set_bib(Bib),
    format(string(S1), "\\includegraphics[width=1cm]{~w} \\cite{k} \\includegraphics{img/in}", [Q]),
    format(string(S2), "\\includegraphics{~w}\\inputx{y}\\input{gone}", [R]),
    session_do(add(figure, "A", S1, 0-0), ok(A)), session_do(add(figure, "B", S2, 0-50), ok(B)),
    session_save(Lcp), session_doc(D0),
    directory_file_path(Dir, 'z.zip', Zip),
    package(Zip, report(Names, Missing)),
    assertion(Missing == [gone]),
    assertion(Names == ['a-preamble.tex', 'a.lcp', 'a.tex', 'files/same-2.png', 'files/same.png',
                        'img/in.png', 'j.cls', 'refs.bib']),
    session_doc(D1), assertion(D1 == D0),     % the project did not change
    zip_open(Zip, read, Z, []), zipper_members(Z, Members), msort(Members, Sorted),
    assertion(Sorted == Names),
    zipper_goto(Z, file('files/same-2.png')), zipper_open_current(Z, In, []),
    read_string(In, _, Data), close(In), assertion(Data == "Q"),
    zipper_goto(Z, file('a.lcp')), zipper_open_current(Z, In2, [encoding(utf8)]),
    read_string(In2, _, Saved), close(In2), zip_close(Z),
    put(Dir, 'new/a.lcp', Saved), directory_file_path(Dir, 'new/a.lcp', New),
    load_doc(New, D2, Settings),
    assertion(memberchk(bibliography('refs.bib'), Settings)),
    doc_node(D2, A, node(_, _, _, T1, _, _)), doc_node(D2, B, node(_, _, _, T2, _, _)),
    assertion(T1 == "\\includegraphics[width=1cm]{files/same-2.png} \\cite{k} \\includegraphics{img/in}"),
    assertion(T2 == "\\includegraphics{files/same.png}\\inputx{y}\\input{gone}").

test(next_file, all(C-P == ["\\includegraphics"-"a.png", "\\input"-"b"])) :-
    member(T, ["%\\includegraphics{old.png}\n\\includegraphics[trim={0 0 1 0},clip]{a.png}",
               "% see \\includegraphics\n\\emph{word} \\includegraphicsx{y} \\input{b}"]),
    lc_package:next_file(T, Before, C, P, After),
    atomics_to_string([Before, P, After], T1), assertion(T1 == T).
test(rewritten_passages, [ setup(( tmp_file(lc, Dir), make_directory(Dir) )),
                           cleanup(delete_directory_and_contents(Dir)),
                           forall(member(B-L, [2-_, 5-9])) ]) :-  % all the path, or a part of it
    forall(member(N, ['q/old.png', 'q/new.png', 'q/end.png']), put(Dir, N, N)),
    findall(P, ( member(N, ['q/old.png', 'q/new.png', 'q/end.png']), directory_file_path(Dir, N, P) ), [Old, New, End]),
    format(string(I0), "\\includegraphics{~w}", [Old]), format(string(I1), "\\includegraphics{~w}", [New]),
    format(string(S0), "a ~w b \\includegraphics{~w}", [I0, End]),
    session_reset, session_do(add(text, "T", S0, 0-0), ok(Id)),
    (   var(L) -> string_length(I0, L), By = I1 ; By = "XX" ),
    session_do(rewrite(Id, B, L, By), ok),
    directory_file_path(Dir, 'z.zip', Zip), package(Zip, report(Names, _)),
    assertion(memberchk('files/old.png', Names)), assertion(memberchk('files/end.png', Names)),
    zip_open(Zip, read, Z, []),
    zipper_goto(Z, file('z.tex')), zipper_open_current(Z, In, [encoding(utf8)]), read_string(In, _, Tex), close(In),
    zipper_goto(Z, file('z.lcp')), zipper_open_current(Z, In2, [encoding(utf8)]), read_string(In2, _, Lcp), close(In2),
    zip_close(Z),
    assertion(sub_string(Tex, _, _, _, "a \\includegraphics{files/old.png} b \\includegraphics{files/end.png}")),
    put(Dir, 'z.lcp', Lcp), directory_file_path(Dir, 'z.lcp', File),
    session_load(File), session_passages(Id, Ps), assertion(Ps = [_]),
    (   By == I1
    ->  assertion(memberchk('files/new.png', Names)),
        assertion(Ps == [passage(2, "\\includegraphics{files/new.png}", "\\includegraphics{files/old.png}")])
    ;   true
    ),
    session_article_doc(D), doc_node(D, Id, node(_, _, _, S, _, _)),
    assertion(S == "a \\includegraphics{files/old.png} b \\includegraphics{files/end.png}").

:- end_tests(package).

:- begin_tests(insert).

test(new_image, T == text("\\includegraphics[width=0.8\\linewidth]{img/a b.png}")) :-
    absolute_file_name('x/p.lcp', P), absolute_file_name('x/img/a b.png', F),
    image_text(F, P, " \n", T).
test(other_image, T == text("\\centering\\includegraphics[width=3cm]{b.pdf} {x}")) :-
    absolute_file_name('x/p.lcp', P), absolute_file_name('x/b.pdf', F),
    image_text(F, P, "\\centering\\includegraphics[width=3cm]{a.png} {x}", T).
test(image_with_options, all(T == ["%\\includegraphics{no}\n\\includegraphics*[trim={0 0 1 0},clip] {b.pdf}",
                                   "\\includegraphics[width=0.8\\linewidth]{b.pdf}"])) :-
    member(T0, ["%\\includegraphics{no}\n\\includegraphics*[trim={0 0 1 0},clip] {a.png}", "\r\n"]),
    absolute_file_name('x/p.lcp', P), absolute_file_name('x/b.pdf', F),
    image_text(F, P, T0, text(T)).
test(not_an_image_text, fail) :- image_text('/x/b.pdf', none, "\\begin{tikzpicture}", _).
test(outside_folder, F == Q) :-
    absolute_file_name('x/p.lcp', P), absolute_file_name('y/b.pdf', F),
    image_text(F, P, "\\includegraphics{}", text(T)),
    atomics_to_string(["\\includegraphics{", F, "}"], T), Q = F.
test(refused, all(E == ['x.svg', 'a%b.png', 'x.tiff'])) :-
    member(E, ['x.svg', 'x.PNG', 'a%b.png', 'x.tiff']),
    image_text(E, none, "", problem(_)).
test(title, T == "The main window") :- image_title('C:/a/the-main_window.png', T).
test(empty_table, T == "\\begin{tabular}{ll}\n\\hline\n &  \\\\\n\\hline\n &  \\\\\n\\hline\n\\end{tabular}") :-
    table_text(" \n", 2, 2, T).
test(cells, T == "\\begin{tabular}{lrl}\n\\hline\nA\\&B & n & x\\_1 \\\\\n\\hline\na & 1,5 & $x_1$ \\\\\nb & 20\\% &  \\\\\n\\hline\n\\end{tabular}") :-
    table_text("A&B\tn\tx_1\r\na\t1,5\t$x_1$\r\nb\t20%\r\n", 9, 9, T).
test(bars, T == T2) :-
    table_text("a | b\n1 | 2", 1, 1, T), table_text("a\tb\n1\t2", 1, 1, T2).
test(one_undo_step, D1-S == D0-"x") :-
    session_reset, session_doc(D0),
    session_do(add(table, "T", "x", 0-0), ok(Id)),
    session_doc(D), doc_node(D, Id, node(_, _, _, S, _, _)),
    session_undo, session_doc(D1).

:- end_tests(insert).

:- begin_tests(session).

% any observer, without graphics
:- dynamic seen/1.
note(lc(document(_))) :- !, assertz(seen(document)).
note(lc(text(_, Id))) :- !, assertz(seen(text(Id))).
note(_).

watch :- retractall(seen(_)), listen(test, lc(E), note(lc(E))).

test(events_and_undo, [setup(watch), cleanup(unlisten(test)),
                        L == [document,                    % reset
                              document, document, document, % 2 nodes, 1 edge
                              text(1), text(1),
                              document]]) :-               % undo
    session_reset,
    session_do(add(text, "A", 0-0), ok(1)),
    session_do(add(text, "B", 0-90), ok(2)),
    session_do(connect(1-2), ok),
    session_doc(D0),
    session_do(connect(2-1), cycle([1,2])),       % refusals: no event
    session_do(move(2, 0-(-10)), constraint(1-2)),
    session_doc(D1), assertion(D1 == D0),
    session_edit(1, text, "Aa", ""),
    session_edit(1, text, "Aab", ""),            % a single Undo step
    session_undo,
    session_doc(D2), assertion(D2 == D0),
    findall(E, seen(E), L).

test(redo) :-
    session_reset,
    session_do(add(text, "A", 0-0), ok(1)), session_do(add(text, "B", 0-90), ok(2)),
    session_edit(1, text, "A", "x"), session_doc(D1),
    session_undo, session_undo, session_redo, session_redo,
    session_doc(D2), assertion(D2 == D1),
    assertion(\+ session_redo),
    session_undo, session_edit(1, text, "A", "y"),       % a change forgets the rest
    assertion(\+ session_redo).

:- end_tests(session).

:- begin_tests(layout).

sizes(doc(Ns, _, _), Sizes) :-        % different heights, as with long titles
    findall(I-size(170, H), ( member(node(I,_,_,_,_,_), Ns), H is 40+21*(I mod 3) ), Sizes).

overlap(A-(XA-YA), B-(XB-YB), Sizes) :-
    memberchk(A-size(WA,HA), Sizes), memberchk(B-size(WB,HB), Sizes),
    XA < XB+WB, XB < XA+WA, YA < YB+HB, YB < YA+HA.

test(empty, Ps == []) :- empty_doc(D), layout_positions(D, [], Ps).
test(random_graphs) :-
    set_random(seed(20261224)),
    forall(between(1, 40, _),
           ( random_doc(15, 25, D), sizes(D, Sizes),
             layout_positions(D, Sizes, Ps),
             assertion(arrange(D, Ps, _)),           % same text order
             arrange(D, Ps, D1), assertion(valid_doc(D1)),
             assertion(\+ ( append(_, [P|Rest], Ps), member(Q, Rest),
                            overlap(P, Q, Sizes) )) )).
test(columns) :-                            % 3 would hide the arrow from 2 to 4
    empty_doc(D0),
    foldl([K, A0, A]>>( add_node(A0, K, "t", 0-0, A1, I), Y is I*90,
                        move_node(A1, I, 0-Y, ok(A)) ),
          [section, text, text, text, figure], D0, D1),
    add_edge(D1, 2-4, ok(D)), sizes(D, Sizes), layout_positions(D, Sizes, Ps0),
    msort(Ps0, Ps), findall(X, member(_-(X-_), Ps), Xs),
    assertion(Xs == [30, 230, 430, 230, 630]).
% null control: positions given to the wrong nodes must be refused
test(wrong_positions_refused, fail) :-
    linked(D), arrange(D, [1-(0-200), 2-(0-100), 3-(0-0)], _).
test(one_undo, D1 == D0) :-
    session_reset,
    session_do(add(text, "A", 0-0), ok(1)),
    session_do(add(text, "B", 300-5), ok(2)),
    session_do(connect(1-2), ok),
    session_doc(D0), sizes(D0, Sizes), layout_positions(D0, Sizes, Ps),
    session_do(arrange(Ps), ok),
    session_doc(D), assertion(D \== D0),
    session_undo, session_doc(D1).

:- end_tests(layout).

:- begin_tests(latex).

test(body) :-
    linked(D0), update_node(D0, 1, section, "Methods", "Text.", D),
    doc_body(D, S),
    sub_string(S, I, _, _, "\\section{Methods}\nText."),
    sub_string(S, J, _, _, "% [node 2] B"), !,
    assertion(I < J).
test(keeps_foreign_file, error(permission_error(_,_,_))) :-
    tmp_file(lc, B), atom_concat(B, '.tex', F),
    setup_call_cleanup(open(F, write, O), write(O, "mine"), close(O)),
    base(D), export_tex(D, F).

% .tex and preamble exported before the program was translated into English
test(updates_old_export) :- in_dir(old_export).
old_export(Dir, F) :-
    directory_file_path(Dir, 'paper-preambolo.tex', Pre),
    put(Pre, "% mine"),
    put(F, "% Generato da LogicalCompose: le modifiche fatte qui vengono sovrascritte.\n"),
    base(D), export_tex(D, F),
    read_file_to_string(F, S, []),
    assertion(sub_string(S, _, _, _, "\\input{paper-preambolo.tex}")),
    read_file_to_string(Pre, P, []), assertion(P == "% mine"),
    directory_files(Dir, Fs), length(Fs, N), assertion(N == 4).   % incl. . and ..

put(File, S) :-
    setup_call_cleanup(open(File, write, O), write(O, S), close(O)).

in_dir(Goal) :-
    tmp_file(lc, Dir0), atom_concat(Dir0, ' with spaces è', Dir),
    make_directory(Dir),
    directory_file_path(Dir, 'paper.tex', F),
    call_cleanup(call(Goal, Dir, F), delete_directory_and_contents(Dir)).

test(pdf) :- in_dir(pdf_ok).
pdf_ok(Dir, F) :-
    linked(D0), update_node(D0, 2, text, "B", "Naïve $x^2$.", D),
    export_tex(D, F), compile_tex(F, R),
    assertion(R = ok(_)),
    directory_files(Dir, Fs0), msort(Fs0, Fs),
    assertion(Fs == ['.', '..', 'paper-preamble.tex', 'paper.pdf', 'paper.tex']).

test(error_in_node) :- in_dir(pdf_bad).
pdf_bad(_, F) :-
    linked(D0), update_node(D0, 3, text, "C", "One line.\n\\nosuchcommand", D),
    export_tex(D, F), compile_tex(F, R),
    assertion(R = failed(3, _)).

% Text of an equation, what must be in the LaTeX, what must not
equation("x = 1", "\\begin{equation}\\label{eq:e}\nx = 1\n\\end{equation}", "aligned").
equation("x = 1\n\n+ 2\n", "\nx = 1\n+ 2\n", "\n\n").
equation("a &= 1 \\\\\nb &= 2", "\\begin{aligned}", "$").
equation("f = \\begin{array}{ll} 1 & 2 \\\\ 3 & 4 \\end{array}", "\\begin{equation}", "aligned").
equation("\\sum_{\\substack{i \\\\ j}} x \\& y % & \\\\", "\\begin{equation}", "aligned").
equation("x \\label{eq:mine}", "\\begin{equation}\nx", "eq:e}").
equation("$$x$$", "$$x$$", "equation}").
equation("\\[x\\]", "\\[x\\]", "equation}").
equation("\\begin{align*} x &= 1 \\\\ y &= 2 \\end{align*}", "align*", "equation}").

equation("",        "\\begin{equation}\\label{eq:e}\n\\end{equation}", "\n\n").   % just inserted
equation(" \r\n\n", "\\begin{equation}\\label{eq:e}\n\\end{equation}", "\n\n").
equation_doc(Text, D) :-
    empty_doc(D0), add_node(D0, text, "T", 0-0, D1, 1), add_node(D1, equation, "E", 0-90, D2, 2),
    update_node(D2, 1, text, "T", "Before", D3), update_node(D3, 2, equation, "E", Text, D4),
    set_label(D4, 2, "eq:e", D).

test(equation, [forall(equation(Text, Yes, No))]) :-
    equation_doc(Text, D), node_latex(D, 2, S),
    assertion(sub_string(S, _, _, _, Yes)), assertion(\+ sub_string(S, _, _, _, No)).
test(equation_in_paragraph) :-              % no empty line before it
    equation_doc("x", D), doc_body(D, S),
    assertion(sub_string(S, _, _, _, "Before\n% [node 2] E\n\\begin{equation}")).
test(equation_ref) :-
    equation_doc("x", D), missing_ref(D, 1-2, 1, 2, [T]),
    add_ref(D, 1, 2, T, Ts, _), assertion(Ts == [1-"Before \\eqref{eq:e}"]).
test(equation_own_label) :-
    equation_doc("x \\label{eq:mine}", D), node_name(D, 2, N), assertion(N == "eq:mine").
test(equations_compile) :- in_dir(equations_pdf).
equations_pdf(_, F) :-
    empty_doc(D0),
    findall(T, equation(T, _, _), Ts),
    foldl([T, A0, A]>>( add_node(A0, equation, "E", 0-0, A1, I), J is I*90,
                        update_node(A1, I, equation, "E", T, A2), move_node(A2, I, 0-J, ok(A3)),
                        relabel(A3, I, A) ), Ts, D0, D),
    export_tex(D, F), compile_tex(F, R), !,
    assertion(R = ok(_)).

test(keywords) :-                          % each class has its own command and place
    text_keywords(" graphs ; a, b;; graphs", K0), assertion(K0 == ["graphs", "a, b"]),
    text_keywords("graphs, order", Ks), assertion(Ks == ["graphs", "order"]),
    A = article("", [], "", Ks),
    article_facts(A, Facts), article_facts(A1, Facts), assertion(A1 == A),
    forall(member(Class-Part, ["elsarticle"-"\\end{abstract}\n\n\\begin{keyword}\ngraphs \\sep order\n\\end{keyword}",
                               "IEEEtran"-"\\end{abstract}\n\n\\begin{IEEEkeywords}\ngraphs, order\n",
                               "llncs"-"\\keywords{graphs \\and order}\n\\end{abstract}",
                               "article"-"\\textbf{\\keywordsname:} graphs, order\\par\n\\end{abstract}"]),
           ( format(string(Pre), "\\documentclass{~w}~n", [Class]),
             front_tex(A, Pre, "Text.\n", S), assertion(once(sub_string(S, _, _, _, Part))) )),
    front_tex(A, "\\documentclass{article}\n\\usepackage[english,italian]{babel}", "", S2),
    assertion(once(sub_string(S2, _, _, _, "{Parole chiave}"))),
    front_tex(A, "\\documentclass{llncs}\\keywords{x}", "Text.\n", S3), assertion(\+ sub_string(S3, _, _, _, "graphs")).

test(springer, [forall(member(As-S, [
        [author("A","",""), author("B","","")]            -"\\author{A \\and B}\n\\institute{}",
        [author("A","U","a@x"), author("B","U","")]       -"\\author{A \\and B}\n\\institute{U\\\\ \\email{a@x}}",
        [author("A","","a@x")]                            -"\\author{A}\n\\institute{\\email{a@x}}",
        [author("A","U",""), author("B","","")]           -"\\author{A\\inst{1} \\and B}\n\\institute{U}",
        [author("A","","a@x"), author("B","U","")]        -"\\author{A\\inst{1} \\and B\\inst{2}}\n\\institute{\\email{a@x}\n\\and U}",
        [author("A","U",""), author("B","V","b@x")]       -"\\author{A\\inst{1} \\and B\\inst{2}}\n\\institute{U\n\\and V\\\\ \\email{b@x}}" ]))]) :-
    lc_article:authors_tex("llncs", As, T), assertion(once(sub_string(T, 0, _, _, S))).
test(authors_on_lines) :-
    text_authors("Ann \\\\\n Dept. X\\\\ \nUniv. Y\na_b@x.y\n\n\nBob\n\nCarl\nE-mail: c@x\n", As),
    assertion(As == [author("Ann", "Dept. X\nUniv. Y", "a_b@x.y"), author("Bob", "", ""), author("Carl", "E-mail: c@x", "")]),
    authors_text(As, T), text_authors(T, As1), assertion(As1 == As),
    As = [Ann, Bob|_],
    forall(member(Class-S, ["article"-"\\author{Ann\\\\ Dept. X\\\\ Univ. Y\\\\ \\texttt{a\\_b@x.y} \\and Bob}\n",
                            "IEEEtran"-"\\author{Ann\\thanks{Dept. X, Univ. Y. \\texttt{a\\_b@x.y}}, Bob}\n",
                            "llncs"-"\\author{Ann\\inst{1} \\and Bob}\n\\institute{Dept. X\\\\ Univ. Y\\\\ \\email{a\\_b@x.y}}\n",
                            "elsarticle"-"\\author[1]{Ann}\n\\ead{a_b@x.y}\n\\author{Bob}\n\\address[1]{Dept. X, Univ. Y}\n"]),
           ( lc_article:authors_tex(Class, [Ann, Bob], S1), assertion(S1 == S) )).
test(authors_with_semicolons) :-            % one for each line; also what is saved from them
    text_authors("Ann; Dept. X; Univ. Y; a@x\nBob; b@x\nCarl", As),
    assertion(As == [author("Ann", "Dept. X; Univ. Y", "a@x"), author("Bob", "", "b@x"), author("Carl", "", "")]),
    authors_text(As, T), text_authors(T, As1), assertion(As1 == As),
    text_authors(" \n\n", None), assertion(None == []).
test(authors_compile, [forall(member(Template, ["", "Springer LNCS", "Elsevier", "IEEE journal", "IEEE conference"]))]) :-
    in_dir(authors_pdf(Template)).
authors_pdf(Template, _, F) :-
    linked(D), templates(Ps),
    ( Template == "" -> T = "" ; member(T-_, Ps), once(sub_string(T, _, _, _, Template)) ),
    !,
    export_tex(D, none, article("T", [author("Ann", "Dept. X\nUniv. Y", "a_b@x.y"), author("Bob", "", "")], T, []), F),
    compile_tex(F, R), assertion(R = ok(_)).
test(springer_compiles, [condition(( catch(process_create(path(kpsewhich), ['llncs.cls'], [stdout(null), stderr(null), process(P)]), _, fail),
                                     process_wait(P, exit(0)) ))]) :- in_dir(springer_pdf).
springer_pdf(_, F) :-
    linked(D),
    export_tex(D, none, article("T", [author("A","","a_b@x.y"), author("B","U",""), author("C","","")], "Springer LNCS", []), F),
    compile_tex(F, R), assertion(R = ok(_)).

test(turtle_ref, P == 'x:ref_') :-          % ref is for \ref in the text
    lc_turtle:arrow_triple(arrow(1, 2, dotted, "ref"), 'x:', rdf('x:n1', P, 'x:n2')), !.

test(stderr_is_read) :-                     % what a program says there
    lc_latex:run_program(bibtex, ['--no-such-option'], '.', Status, Log),
    assertion(Status \== exit(0)), assertion(Log \== "").
test(last_words, M == "latexmk failed. It said: No script engine. perl.exe") :-
    lc_latex:log_error("latexmk: x\r\nNo script engine.\r\n\r\n  perl.exe\r\n", 'a.tex', 0, M).
test(no_perl, M == "latexmk failed. It said: MiKTeX could not find the script engine 'perl' which is required to execute 'latexmk'.") :-
    lc_latex:log_error("\r\nSorry, but latexmk did not succeed for the following reason:\r\n\r\n  \c
        MiKTeX could not find the script engine 'perl' which is required to execute 'latexmk'.\r\n\r\nRemedy:\r\n\r\n  \c
        Make sure 'perl' is installed on your system.\r\n", 'a.tex', 0, M).

%   A log is broken after 79 characters, but a line may also have just as many

log_doc(Log, Ps) :- in_dir(log_problems_in(Log, Ps)).
log_problems_in(Parts, Ps, _, F) :-
    linked(D0), update_node(D0, 2, text, "B", "Text.", D), export_tex(D, F),
    tex_nodes(F, Nodes), memberchk(Line-2, Nodes),
    findall(S, ( member(P, ["\\openout1 = `x'."|Parts]), ( P = at(Fmt) -> format(string(S), Fmt, [Line]) ; S = P ) ), Ss),
    atomic_list_concat(Ss, '\n', Log),
    log_problems(F, Log, "", Ps).
line_79(End, S) :-
    string_length(End, L), N is 79-L, length(Cs, N), maplist(=(0'a), Cs),
    format(string(S), "~s~s", [Cs, End]).

test(full_line_before_error) :-
    line_79("", A), log_doc([A, at("paper.tex:~d: Undefined control sequence.")], Ps),
    assertion(Ps == [problem(error, 2, "Undefined control sequence.")]),
    log_doc([A, at("C:/b/paper.tex:~d: Undefined control sequence.")], Qs), assertion(Qs == Ps).
test(broken_line) :-                        % null control: these are one line
    line_79("C:/", A), log_doc([A, at("paper.tex:~d: Undefined control sequence.")], Ps),
    assertion(Ps == [problem(error, 2, "Undefined control sequence.")]),
    line_79("C:/pa", B), log_doc([B, at("per.tex:~d: Undefined control sequence.")], Qs), assertion(Qs == Ps).
test(problems_of_another_project, Ps == []) :-      % neither has a file
    session_reset, session_do(add(text, "X", "A text.", 0-0), ok(1)), session_doc(D),
    problems_compiled(D, [problem(error, 0, "in the preamble")]),
    problems(Qs), assertion(Qs == [problem(error, 0, "in the preamble")]),
    session_reset, session_do(add(text, "X", "A text.", 0-0), ok(1)), problems(Ps).
test(known_problem) :-                      % the whole name, not a part of it
    Live = [problem(warning, 1, "Refers to fig:a, but nothing has that label"),
            problem(warning, 1, "kahn is not in the .bib file")],
    forall(member(M, ["Reference `fig:a' on page 1 undefined", "Citation `kahn' on page 1 undefined"]),
           assertion(lc_problems:known(Live, problem(warning, 0, M)))),
    forall(member(M, ["Reference `a' on page 1 undefined", "Citation `k' on page 1 undefined", "Label `fig:a' multiply defined"]),
           assertion(\+ lc_problems:known(Live, problem(warning, 0, M)))).

:- end_tests(latex).

:- begin_tests(abstract, [cleanup(session_reset)]).

parts(D) :-                                 % the text of Methods is in another idea
    D = doc([node(1,abstract,"Abstract","",0,0), node(2,subsection,"Background","Old $x$.",0,50),
             node(3,subsection,"Methods","",0,100), node(4,text,"T","New.",0,150), node(5,subsection,"Why?","So.",0,200),
             node(6,section,"Intro","",0,250), node(7,subsection,"Aim","One.",0,300)], [], [5-"sec:why", 7-"sec:aim"]).

test(container, B-C == [1,2,3,4,5]-[6,7]) :- parts(D), block(D, 1, B), block(D, 6, C).
test(one_environment) :-
    parts(D), doc_body(D, S0), split_string(S0, "\n", "", Ls0),
    exclude([L]>>( L == "" ; string_concat("%", _, L) ), Ls0, Ls),
    assertion(Ls == ["\\begin{abstract}", "\\textbf{Background:} Old $x$.", "\\textbf{Methods:} ", "New.",
                     "\\textbf{Why?} So.", "\\end{abstract}", "\\section{Intro}", "\\subsection{Aim}", "One."]),
    assertion(sub_string(S0, _, _, _, "\\textbf{Methods:} \n% [node 4] T\nNew.")).     % one paragraph
test(no_number_no_label, Ls == ["sec:aim"]) :-
    parts(D), findall(L, ( member(I, [5,7]), own_label(D, I, L) ), Ls).
test(text_before_a_section, B == [1,2]) :-  % as before: a text is in the abstract, a figure is not
    block(doc([node(1,abstract,"A","a",0,0), node(2,text,"T","t",0,50), node(3,figure,"F","f",0,100)], [], []), 1, B).
test(several, Ids == [2]) :-                % a warning only if they are really more than one
    parts(D),
    findall(I, ( lc_problems:live(doc([node(1,abstract,"A","a",0,0), node(2,abstract,"B","b",0,50)], [], []), problem(_, I, M)),
                 string_concat("Another", _, M) ), Ids),
    assertion(\+ ( lc_problems:live(D, problem(_, _, M)), string_concat("Another", _, M) )).
test(conclusions_of_the_abstract) :-        % are not those of the article
    D = doc([node(1,abstract,"A","",0,0), node(2,subsection,"Conclusions","Short.",0,50), node(3,section,"Conclusions","Long.",0,100), node(4,section,"X","Y.",0,150)], [], []),
    ai_article_question(conclusions, D, "T", question(_, article(B), _, _)),
    assertion(sub_string(B, _, _, _, "Short.")), assertion(\+ sub_string(B, _, _, _, "Long.")).
test(compiled, [condition(absolute_file_name(path(latexmk), _, [access(execute), extensions(['', exe]), file_errors(fail)]))]) :-
    parts(D), tmp_file(lc, Dir), make_directory(Dir), directory_file_path(Dir, 'a.tex', Tex),
    export_tex(D, Tex), compile_tex(Tex, R), assertion(R = ok(_)),
    no_article(A), render_doc(D, context(none, none, A, []), 600, Dir2, Rs),
    forall(member(I, [1,2,3,4,5,7]), assertion(memberchk(I-image(_), Rs))),
    delete_directory_and_contents(Dir2), delete_directory_and_contents(Dir).

:- end_tests(abstract).

:- begin_tests(variables, [cleanup(session_reset)]).

vars([variable("n", 0, "120"), variable("total", 0, "\\inteval{\\n+30}"), variable("vect", 1, "\\mathbf{#1}")]).

%   Variable, and part of what is wrong with it, or ok
checked(variable("rate", 0, "12.5\\%"), ok).
checked(variable("pair", 2, "(#1, #2)"), ok).
checked(variable("rate", 0, "12.5%"), "\\%").
checked(variable("n2", 0, "x"), "letters").
checked(variable("età", 0, "x"), "letters").
checked(variable("", 0, "x"), "name").
checked(variable("ended", 0, "x"), "end").
checked(variable("alpha", 0, "x"), "LaTeX").
checked(variable("n", 0, "x"), "already a variable").
checked(variable("mine", 0, "x"), "preamble").
checked(variable("other", 0, "x"), "preamble").
checked(variable("rate", 0, " "), "stands for").
checked(variable("rate", 0, "{x"), "braces").
checked(variable("rate", 0, "}{"), "braces").
checked(variable("rate", 0, "\\{"), ok).
checked(variable("rate", 0, "x\\"), "braces").
checked(variable("rate", 0, "#1"), "no arguments").
checked(variable("rate", 1, "#2"), "#1 to #1").
checked(variable("rate", 0, "\\rate"), "by itself").

test(problem, [forall(checked(V, Expected))]) :-
    vars(Vs),
    (   variable_problem(V, none, Vs, "\\newcommand*{\\mine}{x} \\def\\other{y} % \\def\\rate{z}\n", M) -> true ; M = ok ),
    (   Expected == ok -> assertion(M == ok) ; assertion(sub_string(M, _, _, _, Expected)) ).
test(cycle, true(sub_string(M, _, _, _, "by itself"))) :-
    vars(Vs), variable_problem(variable("n", 0, "\\total"), "n", Vs, "", M), !.
test(same_name) :-                          % null control: "n" changes its value
    vars(Vs), assertion(\+ variable_problem(variable("n", 0, "130"), "n", Vs, "", _)).

lost("a \\n of b", text, yes).
lost("a \\n\nof b", text, yes).
lost("\\n (x)", text, yes).
lost("\\n \\emph{x}", text, yes).
lost("\\n{} of", text, no).
lost("\\n\\ of", text, no).
lost("\\n, of", text, no).
lost("\\n \\\\ of", text, no).
lost("\\n\n\nof", text, no).
lost("\\nn of", text, no).
lost("\\\\n of", text, no).
lost("$\\n x$", text, no).
lost("\\n x", equation, no).
lost("% \\n of", text, no).
lost("\\vect x", text, no).
test(lost_blank, [forall(lost(T, K, Expected))]) :-
    vars(Vs), ( lost_blank(Vs, K, T, "n") -> R = yes ; R = no ), assertion(R == Expected).

test(rename, T == "\\m{} \\nn \\\\n $\\m^2$") :- rename_in("n", "m", "\\n{} \\nn \\\\n $\\n^2$", T).
test(value) :-
    forall(member(V-T0-T, ["12"-"\\n{} a \\n b \\n"-"12 a 12 b 12", "ab"-"\\emph\\n x"-"\\emph{ab} x",
                           "\\pi"-"\\n{}x"-"\\pi{}x", "12"-"\\nn"-"\\nn"]),
           ( value_in("n", V, T0, S), assertion(S == T) )).
test(behind, Ns == ["total", "n"]) :-
    vars(Vs), variables_behind(Vs, "\\total{}", Us), findall(N, member(variable(N, _, _), Us), Ns).

with_vars(Texts) :-
    session_reset, vars(Vs),
    forall(member(V, Vs), session_set_variable(none, V, ok)),
    forall(nth1(I, Texts, T), ( Y is I*100, session_do(add(text, "T", T, 10-Y), ok(I)) )).
now(Defs, Texts) :-
    session_variables(Vs), findall(N-D, member(variable(N, _, D), Vs), Defs),
    session_doc(D0), doc_order(D0, Ids), findall(T, ( member(I, Ids), doc_node(D0, I, node(_, _, _, T, _, _)) ), Texts).

test(none_behind, fail) :- vars(Vs), variables_behind(Vs, "a", [_|_]).     % and does not loop

test(rename_everywhere) :-                  % one step of Undo
    with_vars(["\\n{} a", "b"]), now(D0, T0),
    session_set_variable("n", variable("m", 0, "121"), ok), now(D1, T1),
    assertion(D1-T1 == ["m"-"121", "total"-"\\inteval{\\m+30}", "vect"-"\\mathbf{#1}"]-["\\m{} a", "b"]),
    session_undo, now(D2, T2), assertion(D2-T2 == D0-T0),
    session_redo, now(D3, T3), assertion(D3-T3 == D1-T1).
test(delete_puts_the_value) :-
    with_vars(["\\n{} a"]), session_set_variable("n", none, ok), now(D, T),
    assertion(D-T == ["total"-"\\inteval{120+30}", "vect"-"\\mathbf{#1}"]-["120 a"]).
test(refused) :-
    with_vars(["\\vect{x} \\n{}", "c"]), now(D0, T0),
    session_set_variable("vect", none, R1), assertion(R1 == arguments),
    session_set_article(article("With \\n{}", [], "", [])),
    session_set_variable("n", none, R2), assertion(R2 == article),
    session_set_variable("n", variable("m", 0, "1"), R3), assertion(R3 == article),
    no_article(A), session_set_article(A),
    session_do(rewrite(1, 0, 8, "\\vect{y}"), ok), now(_, T1),
    session_set_variable("vect", variable("vec", 1, "#1"), R4), assertion(R4 == proposal(1)),
    session_set_variable("n", variable("n", 0, "121"), R5), assertion(R5 == ok),    % the value alone
    now(D2, T2), assertion(T2 == T1), assertion(D2 \== D0), assertion(T0 \== T1).
test(saved) :-
    with_vars(["\\n{}"]), session_variables(Vs), tmp_file_stream(File, O, [extension(lcp), encoding(utf8)]), close(O),
    call_cleanup(( session_save(File), session_reset, session_variables(None), session_load(File) ), delete_file(File)),
    assertion(None == []), session_variables(Us), assertion(Us == Vs).
test(suggested, S == ["\\total{}"-0, "\\vect{}"-1]) :-
    vars(Vs), findall(I-B, ( member(F, ["tota", "vec"]), choices(command(F), Vs, [choice(_, I, B)|_]) ), S).
test(known_to_the_model) :-                 % with the values behind it, and only those
    with_vars(["In \\total{} cases."]), session_doc(D), ai_question(points, D, "T", 1, none, question(_, _, [P], _)),
    forall(member(X, ["\\newcommand{\\n}{120}", "\\newcommand{\\total}"]), assertion(sub_string(P, _, _, _, X))),
    assertion(\+ sub_string(P, _, _, _, "\\newcommand{\\vect}")).
test(compiled, [condition(absolute_file_name(path(pdftotext), _, [access(execute), extensions(['', exe]), file_errors(fail)]))]) :-
    with_vars(["Of \\total{} people, \\n{} said $\\vect{x}$."]), session_doc(D), session_variables(Vs),
    no_article(A0), A0 = article(_, As, T, Ks), A = article("About \\n{} people", As, T, Ks),
    tmp_file(lc, Dir), make_directory(Dir), directory_file_path(Dir, 'v.tex', Tex), directory_file_path(Dir, 'v.pdf', Pdf),
    export_tex(D, none, A, Vs, Tex), compile_tex(Tex, R), assertion(R = ok(_)),
    process_create(path(pdftotext), [Pdf, '-'], [stdout(pipe(O))]), read_string(O, _, S), close(O),
    forall(member(X, ["About 120 people", "Of 150 people, 120 said"]), assertion(sub_string(S, _, _, _, X))),
    export_tex(D, none, A, [], Tex), compile_tex(Tex, R0), assertion(R0 = failed(_, _)),     % null control
    render_doc(D, context(none, none, A, Vs), 600, Dir2, [1-V]), assertion(V = image(_)),
    delete_directory_and_contents(Dir2), delete_directory_and_contents(Dir).

:- end_tests(variables).

%   Variables computed with R or Python. What may run is kept in a file of the
%   test, not in that of the program.

:- begin_tests(code, [setup(own_consent(Old)), cleanup(old_consent(Old))]).

own_consent(Old) :-
    lc_code:consent_file(Old),
    tmp_file(consent, New),
    retractall(lc_code:consent_file(_)),
    assertz(lc_code:consent_file(New)).

old_consent(Old) :-
    retractall(lc_code:consent_file(_)),
    assertz(lc_code:consent_file(Old)),
    session_reset.

has(Language) :-
    catch(run_codes([code("x", Language, "1", "")], '.', ["x"-ok("1")]), _, fail).

box(Name, Language, Code) :-
    session_set_code(none, variable(Name, 0, "\\textbf{??}"), Language-Code, ok).

calculate(Failed) :-
    session_codes(Codes),
    run_codes(Codes, '.', Results),
    session_set_results(Codes, Results, Failed).

value(Name, Value) :-
    session_variables(Vs), memberchk(variable(Name, 0, Value), Vs).

test(stale_follows_the_order) :-            % a change marks it and those below, of its language
    session_reset,
    box("xa", python, "1"), box("xb", r, "2"), box("xc", python, "3"),
    session_codes(Cs0), code_stamps(Cs0, Ss),
    maplist({Ss}/[code(N, L, C, _), code(N, L, C, S)]>>memberchk(N-S, Ss), Cs0, Cs),
    once(stale_codes(Cs, [])),                                  % null control
    once(select(code("xa", L, _, S), Cs, code("xa", L, "10", S), Cs1)),
    stale_codes(Cs1, Stale), assertion(Stale == ["xa", "xc"]).

test(undo_rename_delete) :-
    session_reset, box("xa", python, "1"), box("xb", python, "2"),
    session_move_code("xb", up), order(O1), assertion(O1 == ["xb", "xa"]),
    session_undo, order(O2), assertion(O2 == ["xa", "xb"]),
    session_set_variable("xa", variable("xz", 0, "\\textbf{??}"), ok), order(O3), assertion(O3 == ["xz", "xb"]),
    session_set_variable("xz", none, ok), order(O4), assertion(O4 == ["xb"]),
    session_undo, order(O5), assertion(O5 == ["xz", "xb"]).

order(Names) :-
    session_codes(Cs), findall(N, member(code(N, _, _, _), Cs), Names).

test(saved_with_value_and_code) :-
    session_reset, box("xa", python, "x = 'à'\nx"),
    session_codes(Codes),
    session_set_results(Codes, ["xa"-ok("7.5")], []),
    tmp_file_stream(File, O, [extension(lcp), encoding(utf8)]), close(O),
    call_cleanup(( session_save(File), session_reset, session_load(File),
                   session_codes(Loaded), value("xa", V), session_stale(Stale) ),
                 delete_file(File)),
    assertion(V == "7.5"), assertion(Stale == []),
    assertion(Loaded = [code("xa", python, "x = 'à'\nx", _)]).

test(allowed_only_what_was_seen) :-
    tmp_file(project, File),
    Codes = [code("xa", python, "1", "")],
    \+ code_allowed(File, Codes),
    allow_code(File, Codes), code_allowed(File, Codes),
    code_allowed(File, [code("xb", python, "1", "other value")]),
    \+ code_allowed(File, [code("xa", python, "2", "")]),
    \+ code_allowed('another.lcp', Codes).

test(code_of_others_needs_consent) :-
    session_reset, box("xa", python, "1"),
    assertion(session_trusted),                                  % written here
    tmp_file_stream(File, O, [extension(lcp), encoding(utf8)]), close(O),
    call_cleanup(( session_save(File), assertion(session_trusted),
                   tmp_file_stream(Other, O2, [extension(lcp), encoding(utf8)]), close(O2),
                   copy_file(File, Other), session_reset, session_load(Other),
                   assertion(\+ session_trusted),
                   box("xb", python, "2"), assertion(\+ session_trusted),
                   delete_file(Other) ),
                 delete_file(File)).

test(python, [condition(has(python))]) :-
    session_reset,
    box("xa", python, "import math\nv = [2.0, 3.5]\nv"),
    box("xb", python, "total = sum(v)"),                        % sees those above
    box("xc", python, "math.pi"),
    box("xd", python, "'città, 50\\\\%'"),
    calculate(Failed), assertion(Failed == []),
    value("xa", A), value("xb", B), value("xc", C), value("xd", D),
    assertion([A, B, C, D] == ["2, 3.5", "5.5", "3.14159265359", "città, 50\\%"]),
    session_stale(S), assertion(S == []).

test(python_errors, [condition(has(python))]) :-          % the others still run
    session_reset,
    box("xa", python, "y"), box("xb", python, "y = 4\ny"),
    box("xc", python, "'50%'"), box("xd", python, "float('nan')"), box("xe", python, "print(1)"),
    calculate(Failed), pairs_keys(Failed, Names),
    assertion(Names == ["xa", "xc", "xd", "xe"]),
    value("xa", A), value("xb", B), assertion(A-B == "\\textbf{??}"-"4"),
    session_stale(S), assertion(S == Names).

test(python_stopped, [condition(has(python))]) :-
    lc_config:ensure_loaded_config,
    setup_call_cleanup(
        asserta(lc_config:value(code, timeout, 2), Ref),
        run_codes([code("xa", python, "while True: pass\n1", "")], '.', [_-R]),
        erase(Ref)),
    assertion(R == error("stopped after 2 seconds")).

test(r, [condition(has(r))]) :-
    session_reset,
    box("xa", r, "v <- c(1500000, 0.25)\nv"),
    box("xb", r, "sum(v)"),
    box("xc", r, "\"città\""),
    box("xd", r, "nothing_here"),
    calculate(Failed), pairs_keys(Failed, Names), assertion(Names == ["xd"]),
    value("xa", A), value("xb", B), value("xc", C),
    assertion([A, B, C] == ["1500000, 0.25", "1500000.25", "città"]).

:- end_tests(code).

:- begin_tests(syntax).

% Text, then the letter of the style of each character
syntax("ab \\cd{e} f", text,         "...ccc{.}..").
syntax("a $x\\b$ c", text,           "..ffccf..").
syntax("$$x$$ a", text,              "fffff..").
syntax("a\\$b\\% c", text,           ".cc.cc..").
syntax("a % $x\nb", text,            "..%%%%..").
syntax("\\[x\\]a\\\\[2pt]$y$", text, "fffff.cc.....fff").
syntax("$a\\text{b $c$ d}e$ f", text, "ffccccc{..fff..}ff..").
syntax("\\begin{align}x\\end{align} y", text, "cccccc{.....}fcccc{.....}..").
syntax("x_{1}", maths,               "ff{f}").
syntax("$a", text,                   "ff").
syntax("}\\", text,                  "{c").

test(syntax, [forall(syntax(Text, Start, Expected0))]) :-
    syntax_parts(Text, Start, Parts),
    string_length(Text, N),
    findall(L, ( between(1, N, I), I0 is I-1,
                 (   member(part(S, F, Len), Parts), I0 >= F, I0 < F+Len
                 ->  memberchk(S-L, [command-c, brace-'{', formula-f, comment-'%'])
                 ;   L = '.' ) ), Ls),
    atomic_list_concat(Ls, Shown0), split_string(Expected0, "}", "", Es),
    atomic_list_concat(Es, '{', Expected),
    assertion(Shown0 == Expected).

:- end_tests(syntax).

:- begin_tests(bib).

sample("@string{jl = {Journal of Logic}}
@article{muller2020, author={M{\\\"u}ller, Jan and Rossi, Anna and Bianchi, B.}, year=2020, journal=jl, month=jan,
  title={A long title about {Nested {Braces}} that BibTeX will certainly break into two lines when it writes it}}
@online{cruz21, editor={de la Cruz, P.}, title={Caf\u00E9 \\& web}, date={2021-03-01}}
@misc{solo, title={Nobody}}
").

in_bib_dir(Name, Text, Goal) :-
    tmp_file(lc_bib, Dir), make_directory(Dir),
    directory_file_path(Dir, Name, Bib),
    setup_call_cleanup(
        ( open(Bib, write, O, [encoding(utf8)]), write(O, Text), close(O) ),
        call(Goal, Dir, Bib),
        delete_directory_and_contents(Dir)).

key(ref(K,_,_,_,_), K).

test(read) :- sample(S), in_bib_dir('my refs.bib', S, read_ok).
read_ok(_, Bib) :-
    bib_refs(Bib, Refs, P), assertion(P == none),
    maplist(key, Refs, Ks), assertion(Ks == ["cruz21","muller2020","solo"]),
    Refs = [ref(_, N1, Y1, T1, _), ref(_, N2, Y2, T2, _), _],
    assertion(N1-Y1-T1 == ["de la Cruz"]-"2021"-"Caf\u00E9 & web"),
    assertion(N2-Y2 == ["Muller","Rossi","Bianchi"]-"2020"),
    assertion(T2 == "A long title about Nested Braces that BibTeX will certainly break into two lines when it writes it"),
    Refs = [_, R2, _], ref_label(R2, L),
    assertion(string_concat("Muller et al. 2020. A long", _, L)),
    forall(member(Q-E, ["m\u00FCller 2020"-["muller2020"], "cafe"-["cruz21"], "zzz"-[]]),
           ( search_words(Q, Ws), include(ref_matches(Ws), Refs, Rs),
             maplist(key, Rs, Found), assertion(Found == E) )).

test(bibtex_failed, error(format(_, _))) :-  % there is nothing to read: not an empty list
    in_bib_dir('refs.bib', "", no_aux).
no_aux(Dir, _) :-
    absolute_file_name(path(bibtex), Exe, [access(execute), extensions(['', exe])]),
    lc_bib:run_bibtex(Exe, Dir, _, _).
test(wrong_entry) :-        % the others are read entirely
    in_bib_dir('bad.bib', "@misc{a, title={A}}\n@misc{b title={B}}\n@misc{c, title={C}}\n", wrong).
wrong(_, Bib) :-
    bib_refs(Bib, Refs, P), maplist(key, Refs, Ks),
    assertion(Ks == ["a","b","c"]), assertion(sub_string(P, 0, _, _, "line 2")).

test(cited, Ks == ["a","b","c","d"]) :-
    cited_keys("x \\cite{a, b} 5\\% \\citep[see][p.~3]{c} % \\cite{no}\n\\\\cite{no} \\nocite{d} \\emph{no}", Ks).

test(relative_path, B-C == 'refs.bib'-Bib) :-
    tmp_file(lc_rel, Dir), make_directory(Dir),
    directory_file_path(Dir, 'p.lcp', File), directory_file_path(Dir, 'refs.bib', Bib0),
    absolute_file_name(Bib0, Bib),
    session_reset, session_set_bib(Bib), session_save(File), load_doc(File, _, Settings), memberchk(bibliography(B), Settings),
    session_reset, assertion(\+ session_bib(_)),
    session_load(File), session_bib(C),
    delete_directory_and_contents(Dir).

%   A project and a .bib file with spaces in the name, up to the PDF
test(pdf) :- sample(S), in_bib_dir('my refs.bib', S, pdf_cites).
pdf_cites(Dir, Bib) :-
    empty_doc(D0), add_node(D0, text, "A", 0-0, D1, 1),
    update_node(D1, 1, text, "A", "See \\cite{muller2020}.", D),
    directory_file_path(Dir, 'my article.tex', Tex),
    export_tex(D, Bib, Tex), compile_tex(Tex, R), assertion(R = ok(_)),
    directory_file_path(Dir, 'my-article-references.bib', Copy), assertion(exists_file(Copy)),
    R = ok(Pdf),
    pdf_text(Pdf, Text), assertion(sub_string(Text, _, _, _, "[1]")),
    assertion(sub_string(Text, _, _, _, "Rossi")), assertion(\+ sub_string(Text, _, _, _, "[?]")),
    update_node(D, 1, text, "A", "Nothing cited", D2),     % must not stop
    export_tex(D2, Bib, Tex), compile_tex(Tex, R2), assertion(R2 = ok(_)),
    update_node(D, 1, text, "A", "See \\cite{muller2020} and \\cite{ghost}.", D3),
    bib_refs(Bib, Refs, _), unknown_citations(D3, Refs, U), assertion(U == [1-"ghost"]),
    export_tex(D3, Bib, Tex), compile_tex(Tex, R3), assertion(R3 = ok(_)).

pdf_text(Pdf, Text) :-
    process_create(path(pdftotext), [Pdf, '-'], [stdout(pipe(O)), stderr(null)]),
    read_string(O, _, Text), close(O).

test(pdf_file_formats) :-
    in_bib_dir('refs.bib', "@misc{a, title={A}}", check_file_formats).
check_file_formats(Dir, Bib) :-
    directory_file_path(Dir, 'sub', Sub), make_directory(Sub),
    directory_file_path(Sub, 'paper.pdf', Pdf0),
    absolute_file_name(Pdf0, Pdf),
    setup_call_cleanup(open(Pdf, write, O), write(O, "x"), close(O)),
    atom_string(Pdf, PdfStr),
    atomic_list_concat(Parts, ':', PdfStr), atomic_list_concat(Parts, '\\:', Escaped0),
    atomic_list_concat(Parts2, '/', Escaped0), atomic_list_concat(Parts2, '\\\\', EscapedWin),
    format(string(Zotero), "Snap:sub/no.html:text/html;Full Text:~w:application/pdf", [EscapedWin]),
    assertion(bib_pdf_file(Bib, Zotero, Pdf)),
    assertion(bib_pdf_file(Bib, ":sub/paper.pdf:PDF", Pdf)),
    assertion(bib_pdf_file(Bib, "sub/paper.pdf", Pdf)),
    assertion(bib_pdf_file(Bib, PdfStr, Pdf)),
    assertion(\+ bib_pdf_file(Bib, ":sub/missing.pdf:PDF", _)).

test(pdf_sources_and_fallback) :-
    in_bib_dir('refs.bib', "", check_pdf_sources).
check_pdf_sources(Dir, Bib) :-
    empty_doc(D0), add_node(D0, text, "P", 0-0, D1, 1),
    update_node(D1, 1, text, "P", "Topological constraints prevent backward dependencies in linear manuscripts.", D),
    directory_file_path(Dir, 'source.tex', Tex),
    export_tex(D, Tex), compile_tex(Tex, ok(Pdf)),
    file_base_name(Pdf, PdfName),
    format(string(BibContent),
           "@article{withpdf, author={Doe, J.}, title={With PDF}, year=2025, file={:~w:PDF}}~n\c
            @article{onlyabs, author={Roe, R.}, title={Only Abs}, year=2024, abstract={Link priorities guide ordering softly.}}~n\c
            @misc{bare, author={Noe, N.}, title={Bare}, year=2023}~n",
           [PdfName]),
    setup_call_cleanup(open(Bib, write, O, [encoding(utf8)]), write(O, BibContent), close(O)),
    bib_abstracts(Bib, AbsPairs),
    memberchk(ref("withpdf", _, _, _, _)-PageText, AbsPairs),
    assertion(sub_string(PageText, _, _, _, "Topological constraints")),
    bib_sources(Bib, ["withpdf", "onlyabs", "bare"], "topological dependencies", Sources),
    Sources = [source(ref("withpdf", _, _, _, _), pdf, Ex, Full),
               source(ref("onlyabs", _, _, _, _), abstract, "Link priorities guide ordering softly.", _),
               source(ref("bare", _, _, _, _), none, "", "")],
    assertion(sub_string(Ex, _, _, _, "Topological constraints")),
    assertion(Ex == Full).

test(unexplained_table_citations) :-
    sample(S), in_bib_dir('refs.bib', S, check_table_citations).
check_table_citations(_, Bib) :-
    session_reset,
    session_set_bib(Bib),
    session_do(add(text, "Related", "We review \\cite{muller2020}.", 10-10), ok(1)),
    session_do(add('table', "Comparison", "\\begin{tabular}{ll} A \\cite{muller2020} & B \\cite{cruz21, ghost} \\end{tabular}", 10-100), ok(2)),
    session_article_doc(Doc1),
    bib_refs(Bib, Refs, _),
    unexplained_table_citations(Doc1, Refs, U1),
    assertion(U1 == [2-"cruz21"]),
    problems(Ps1),
    assertion(memberchk(problem(warning, 2, "cruz21 is cited in this table, but no text of the article discusses it"), Ps1)),
    assertion(\+ memberchk(problem(warning, 2, "ghost is cited in this table, but no text of the article discusses it"), Ps1)),
    session_edit(1, text, "Related", "We review \\cite{muller2020} and \\cite{cruz21}."),
    session_end_edit,
    problems(Ps2),
    assertion(\+ memberchk(problem(warning, 2, "cruz21 is cited in this table, but no text of the article discusses it"), Ps2)),
    session_reset.

:- end_tests(bib).

%   Without Ollama: what the program does with an answer

:- begin_tests(ai, [cleanup(session_reset)]).

one_idea :-
    session_reset,
    session_do(add(text, "A", "One. Two \\cite{k}.", 10-10), ok(1)).

test(proposal_not_in_article) :-
    one_idea, session_article_doc(D0),
    session_do(propose(1, "suggests", "P", "text", 300-20), ok(P)),
    session_proposals(Ps), assertion(Ps == [P]),
    session_article_doc(D1), assertion(D1 == D0),
    session_accept(P), session_doc(D2), session_article_doc(D3), assertion(D3 == D2),
    assertion(\+ session_accept(P)).
test(rewrite_undo_redo_accept) :-
    one_idea, session_doc(D0),
    session_do(rewrite(1, 0, 4, "Uno."), ok),
    session_passages(1, Ps), assertion(Ps == [passage(0, "Uno.", "One.")]),
    session_article_doc(D1), assertion(D1 == D0),
    session_undo, session_doc(D2), assertion(D2 == D0), assertion(\+ session_passages(1, _)),
    session_redo, session_do(put_back(1), ok), session_doc(D3), assertion(D3 == D0),
    session_undo, session_accept(1), session_article_doc(D4), session_doc(D5),
    assertion(D4 == D5), assertion(D4 \== D0).
test(edited_passage_is_accepted) :-
    one_idea, session_do(rewrite(1, 0, 4, "Uno."), ok),
    session_edit(1, text, "A", "Un. Two \\cite{k}."),
    assertion(\+ session_passages(1, _)),
    session_article_doc(D), session_doc(D1), assertion(D == D1).
test(save_and_load) :-
    one_idea, session_do(propose(1, "suggests", "P", "text", 300-20), ok(P)),
    session_do(rewrite(1, 0, 4, "Uno."), ok), session_article_doc(D0),
    tmp_file_stream(File, O, [encoding(utf8), extension(lcp)]), close(O),
    call_cleanup(( session_save(File), session_reset, session_load(File) ), delete_file(File)),
    session_proposals(Ps), assertion(Ps == [P]), session_article_doc(D1), assertion(D1 == D0).

text_and_article(S, A) :-
    session_doc(D), doc_node(D, 1, node(_, _, _, S, _, _)),
    session_article_doc(E), doc_node(E, 1, node(_, _, _, A, _, _)).
one_text(T) :- session_reset, session_do(add(text, "A", T, 10-10), ok(1)).

test(new_inside_old) :-                     % found by its place, not by its text
    T = "In fact, the order matters.", one_text(T),
    session_do(rewrite(1, 0, 27, "the order matters."), ok), session_do(put_back(1), ok),
    assertion(\+ session_passages(1, _)), text_and_article(S, A), assertion(S-A == T-T),
    session_undo, text_and_article(S1, A1), assertion(S1-A1 == "the order matters."-T),
    session_redo, text_and_article(S2, A2), assertion(S2-A2 == T-T).
test(same_text_before) :-
    one_text("yes. No."), session_do(rewrite(1, 5, 3, "yes."), ok),
    session_passages(1, Ps), assertion(Ps == [passage(5, "yes.", "No.")]),
    text_and_article(S, A), assertion(S-A == "yes. yes."-"yes. No.").
test(two_rewrites_undo) :-
    one_text("One. Two."), session_do(rewrite(1, 0, 4, "Uno."), ok), session_do(put_back(1), ok),
    session_do(rewrite(1, 5, 4, "Due."), ok), session_undo, session_undo,
    text_and_article(S, A), assertion(S-A == "Uno. Two."-"One. Two."),
    session_redo, session_redo, text_and_article(S1, A1), assertion(S1-A1 == "One. Due."-"One. Two.").
test(passage_follows_its_text) :-           % and stays grey with changes around it
    one_text("a One. b"), session_do(rewrite(1, 2, 4, "Uno."), ok),
    forall(member(T-P, ["xa Uno. b"-3, "xa Uno. b."-3, "Uno. b."-0, "UUno. b."-1, "Uno."-0, "Uno. Uno."-_, "Uno."-_]),
           ( session_edit(1, text, "A", T), session_passages(1, Ps),
             assertion(Ps = [passage(P, "Uno.", "One.")]) )),
    session_end_edit,
    session_edit(1, text, "A", "a Uno. b"), session_do(replace([1-("A"-"aa Uno. bb")]), ok),
    session_passages(1, Qs), assertion(Qs == [passage(3, "Uno.", "One.")]),
    session_edit(1, text, "A", "aa Un. bb"), assertion(\+ session_passages(1, _)),
    session_undo, session_passages(1, Rs), assertion(Rs == Qs).
test(accepted_stays_accepted) :-            % also in the steps of Undo
    one_text("One."), session_do(rewrite(1, 0, 4, "Uno."), ok),
    session_do(add(text, "B", 0-90), ok(_)), session_do(add(text, "C", 0-190), ok(_)), session_undo,
    session_accept(1), session_undo, assertion(\+ session_passages(1, _)),
    session_redo, session_redo, assertion(\+ session_passages(1, _)),
    text_and_article(S, A), assertion(S-A == "Uno."-"Uno.").
test(no_rewrite_of_a_rewrite) :-
    one_text("One. Two."), session_do(rewrite(1, 0, 4, "Uno."), ok),
    assertion(\+ session_do(rewrite(1, 1, 5, "x"), _)),
    assertion(\+ session_do(rewrite(1, 2, 0, "x"), _)),
    one_text("One. Two."), session_do(rewrite(1, 5, 4, "Uno lungo."), ok),
    assertion(\+ session_do(rewrite(1, 0, 8, "Zero! Uno"), _)),
    session_do(rewrite(1, 0, 4, "Uno."), ok),
    text_and_article(S, A), assertion(S-A == "Uno. Uno lungo."-"One. Two.").
test(version_7) :-                          % rewritten/3, without the place
    tmp_file_stream(File, O, [encoding(utf8), extension(lcp)]),
    format(O, 'node(1,text,"A").~ntext(1,"a Uno.").~nrewritten(1,"Uno.","One.").~nrewritten(1,"gone","x").~n', []), close(O),
    call_cleanup(session_load(File), delete_file(File)),
    session_passages(1, Ps), assertion(Ps == [passage(2, "Uno.", "One.")]).
test(labels_in_a_new_version) :-            % kept; repeated only if both are in the article
    one_text("One. \\label{l}"), session_do(rewrite(1, 14, 0, "\n\nUno. \\label{l}"), ok),
    ref_problems(Ps), assertion(Ps == []),
    session_accept(1), ref_problems(Qs), assertion(Qs == [duplicate(1, "l")]).

test(changes, W == "") :-                   % null control
    lc_ai:changes("a \\cite{x} $a+b$", "b $a + b$ \\cite{x}", W).
test(changes_found, W == "lost \\cite{x}; added \\cite{y}, $c$") :-
    lc_ai:changes("a \\cite{x}", "a \\cite{y} $c$", W).
test(article_question) :-                   % without the part it already has
    D = doc([node(1,abstract,"Abstract","Old.",0,0), node(2,section,"Intro","",0,50), node(3,text,"T","New \\cite{k}.",0,100),
             node(4,section,"Conclusioni","",0,150), node(5,text,"C","End.",0,200)], [], []),
    ai_article_question(abstract, D, "A", question(_, article(B1), _, _)),
    ai_article_question(conclusions, D, "A", question(_, article(B2), _, _)),
    forall(member(B-Yes-No, [B1-"End."-"Old.", B2-"Old."-"End."]),
           ( assertion(sub_string(B, _, _, _, Yes)), assertion(\+ sub_string(B, _, _, _, No)),
             assertion(sub_string(B, _, _, _, "\\cite{k}")), assertion(\+ sub_string(B, _, _, _, "[node")) )).
test(new_numbers, New == ["46", "z"]) :-
    lc_ai:not_in_article("45 of 1,200, 46 and \\cite{k, z}", "45 1,200 \\cite{k}", New).
test(conclusions_answer) :-
    lc_ai:article_part_answer(conclusions, "10", "## Conclusioni\n\nIl 10% e il 10\\%.", article(Items, Note)),
    assertion(Note == ""),
    assertion(Items == [item(section, "Conclusioni", ""), item(text, "Conclusioni", "Il 10\\% e il 10\\%.")]).
test(abstract_answer, [forall(member(T-A, ["This paper presents a new method\nfor graphs.  It works." - same,
                                           "Abstract\nIt works." - "It works.", "**Abstract**\n\nIt works." - "It works.",
                                           "## Un titolo\nIt works." - "It works."]))]) :-
    ( A == same -> S = T ; S = A ),
    lc_ai:article_part_answer(abstract, "", T, article(Items, _)),
    assertion(Items == [item(abstract, "Abstract", S)]).
test(marks_around_an_answer, all(S == ["x\ny", "A line that is long\ny", "x"])) :-
    member(T, ["```latex\nx\ny\n```", "```A line that is long\ny```", "<<<x>>>"]),
    lc_ai:without_marks(T, S).
test(proposals_together) :-                 % one Undo step; the heading takes its text along
    one_idea, session_doc(D0), session_article_doc(A0),
    session_do(propose_all([item(section, "C", "", 40-500), item(text, "C", "x", 300-600)]), ok(Id)),
    session_article_doc(A1), assertion(A1 == A0), session_proposals(Ps), assertion(length(Ps, 2)),
    session_accept(Id), session_proposals(Left), assertion(Left == []),
    session_undo, session_doc(D1), assertion(D1 == D0).
test(text_accepted_with_heading) :-
    one_idea, session_do(propose_all([item(section, "C", "", 40-500), item(text, "C", "x", 40-600)]), ok(Id)),
    T is Id+1, session_accept(T), session_proposals(Left), assertion(Left == []).
test(heading_takes_only_its_text) :-        % another proposal is now below it
    one_idea, session_do(propose_all([item(section, "C", "", 40-500), item(text, "C", "x", 40-600)]), ok(Id)),
    session_do(propose(1, "l", "P", "p", 40-550), ok(P)), T is Id+1,
    session_accept(Id), session_proposals(Left), msort(Left, L), assertion(L == [T, P]).
test(why_of_an_arrow) :-                    % kept with the arrow, lost with it, saved
    D0 = doc([node(2,text,"B","b",0,50), node(1,text,"A","a",0,0)], [arrow(1,2,solid,"")], []),
    set_why(D0, 1-2, solid, why("Because.", author), D1), assertion(valid_doc(D1)),
    assertion(\+ set_why(D0, 2-1, solid, why("x", ai), _)),
    assertion(\+ doc_label(D1, _, _)),
    change_arrow(D1, 1-2, solid, dotted, "supports", ok(D2)),
    assertion(arrow_why(D2, 1-2, dotted, why("Because.", author))),
    tmp_file_stream(File, O, [encoding(utf8), extension(lcp)]), close(O),
    call_cleanup(( save_doc(File, D2), load_doc(File, D3) ), delete_file(File)), assertion(D3 == D2),
    delete_node(D2, 1, D4), assertion(D4 == doc([node(2,text,"B","b",0,50)], [], [])),
    set_why(D1, 1-2, solid, why("", author), D5), assertion(D5 == D0).
test(unblock_question, [nondet]) :-                   % section, note and linked texts, even with no text
    session_reset,
    D0 = doc([node(1,section,"Intro","",0,0), node(2,text,"Gap","Nobody measured it.",0,50),
              node(3,text,"Aim","",0,100), node(4,text,"Far","Unrelated.",0,150)], [arrow(2,3,solid,"leads to")], []),
    set_note(D0, 3, "Say why.", D),
    ai_question(unblock, D, "A", 3, none, question(unblock, idea(_), [P], _)),
    forall(member(S, ["section \"Intro\"", "Say why.", "Nobody measured it.", "leads to", "(no text yet)"]),
           assertion(sub_string(P, _, _, _, S))),
    assertion(\+ sub_string(P, _, _, _, "Unrelated.")).
test(unblock_answer, S == "% ? Why?\n% ? Who?\n% > We saw [...] in 45 cases.\n% > It is [...].") :-   % nothing finished or made up
    lc_ai:openings(idea("45 cases"),
                   _{questions:["Why?", "", "Who?"],
                     openings:["We saw [\u2026] in 45 cases.", "It works.", "In 46 cases, [...].", "It is ...."]},
                   passage(S, "")).
test(first_sentence, [forall(member(T-S, [
        "One. Two."-"One.", "  One, e.g. this, of A. Bundy et al. (2006). Two."-"One, e.g. this, of A. Bundy et al. (2006).",
        "It is 0.5 \\cite{a. B} in $x. Y$. \\emph{Two}."-"It is 0.5 \\cite{a. B} in $x. Y$.",
        "No stop\n\nTwo."-"No stop", "% A note.\nOne? Two."-"One?", "(One.) Two."-"(One.)", "See Fig.~\\ref{a}. Two"-"See Fig.~\\ref{a}.",
        "\\begin{itemize} A. B"-none, ""-none, "\\[ x \\] A."-none]))]) :-
    (   first_sentence(T, B, S1) -> sub_string(T, B, _, _, S1), S2 = S1 ; S2 = none ),
    assertion(S2 == S).
test(smooth_question, [nondet]) :-                    % the end of the new neighbour, and not the rest of it
    D = doc([node(1,section,"Intro","",0,0), node(2,text,"A","First par.\n\nThe end.\n% mine",0,50), node(3,text,"B","This is odd. More.",0,100)], [], []),
    ai_question(smooth, D, "T", 3, passage("This is odd."), question(_, passage(_), [P], none)),
    assertion(sub_string(P, _, _, _, "The end.")),
    forall(member(S, ["First par.", "mine"]), assertion(\+ sub_string(P, _, _, _, S))),
    ai_question(smooth, D, "T", 2, passage("First par."), question(_, _, [Q], none)),
    assertion(sub_string(Q, _, _, _, "the heading \"Intro\"")).
reviewed(D) :-
    D = doc([node(1,abstract,"Abstract","Secret.",0,0), node(2,section,"Intro","",0,50),
             node(3,text,"Aim","We ask \\cite{k} about the BCI.\n% mine",0,100), node(4,section,"Methods","",0,150),
             node(5,text,"How","The BCI, or index, is $x_1$.",0,200)], [arrow(3,5,solid,"leads to")], []).
test(review_question) :-                    % numbers of the window; no abstract, no comments
    reviewed(D), ai_review_question(gaps, D, [1,9,2,3,4,5], "T", question(gaps, review(Ideas, _), [P], _)),
    assertion(length(Ideas, 4)),
    forall(member(S, ["[4] text \"Aim\"\nWe ask", "[4] comes before [6]: \"leads to\""]), assertion(sub_string(P, _, _, _, S))),
    forall(member(S, ["Secret.", "mine"]), assertion(\+ sub_string(P, _, _, _, S))),
    assertion(\+ ai_review_question(gaps, doc([node(1,abstract,"A","x",0,0)], [], []), [1], "T", _)).
test(gaps_checked) :-                       % the quotation decides
    reviewed(D), ai_review_question(gaps, D, [1,2,3,4,5], "T", question(_, review(Ideas, _), _, _)),
    F = _{idea:3, quote:"about the BCI", kind:"prerequisite", missing:"Not 100% clear.", found_in:0},
    lc_ai:review(gaps, Ideas, [], _{findings:[F.put(_{idea:3, quote:"or index", found_in:5}), F.put(found_in, 5), F.put(_{kind:"echo", found_in:5}), F.put(quote, "about the FPS"), F.put(idea, 99)]}, A),
    A = review(_, Text, Note),
    assertion(Text == "\\begin{itemize}\n  \\item 3 \\emph{Aim}, ``about the BCI''. Used before it is explained: Not 100\\% clear.\n\c
                       \s \\item 5 \\emph{How}, ``or index''. Used before it is explained: Not 100\\% clear.\n\\end{itemize}"),
    assertion(sub_string(Note, _, _, 0, "article: 1")),
    lc_ai:review(gaps, Ideas, [], _{findings:[], why_method:5, limits:5}, B), assertion(B = nothing(_)),
    lc_ai:review(gaps, Ideas, [], _{findings:[], why_method:5, limits:0, abbreviations:[_{name:"BCI", common:true, words:""}, _{name:"XX", common:false, words:""}]}, C), C = review(_, T, _),
    assertion(T == "\\begin{itemize}\n  \\item No idea says what the limits of the work are\n\\end{itemize}"),
    lc_ai:review(gaps, Ideas, [], _{findings:[], abbreviations:[_{name:"BCI", common:false, words:"or index"}]}, E), E = review(_, T1, _),
    assertion(sub_string(T1, _, _, _, "3 \\emph{Aim}, ``BCI'': an abb")),
    assertion(lc_ai:explained(Ideas, 5, "BCI", "or index")), assertion(\+ lc_ai:explained(Ideas, 5, "BCI", "BCI, or index")),
    assertion(lc_ai:abbreviations(Ideas, "Its abbreviations: BCI\n\n")),
    P = _{idea:3, quote:"We ask", answered_in:0},       % asked twice, listed once; only the introduction asks
    lc_ai:review(gaps, Ideas, [], _{findings:[F.put(_{kind:"echo", quote:"We ask"})], promises:[P, P.put(answered_in, 5), P.put(quote, "or index")]}, G), G = review(_, T2, _),
    assertion(T2 == "\\begin{itemize}\n  \\item 3 \\emph{Aim}, ``We ask'': no idea answers\n\\end{itemize}").
test(message_checked) :-                    % stated only if it is in the first section
    reviewed(D), ai_review_question(message, D, [1,2,3,4,5], "T", question(_, review(Ideas, _), _, _)),
    A = _{message:"M", respect:"coverage", stated:"claim", idea:3, quote:"We ask \\cite{k} about the BCI.", out_of_focus:[_{idea:5, reason:"R.", advice:"cut"}, _{idea:99, reason:"R.", advice:"cut"}, _{idea:2, reason:"K.", advice:"keep"}]},
    lc_ai:review(message, Ideas, [4], A, review(_, T1, "")),
    lc_ai:review(message, Ideas, [4], A.put(quote, "We ask about the BCI."), review(_, T5, "")), assertion(sub_string(T5, _, _, _, "stated in 3 ")),
    lc_ai:known(message, Ideas, K), assertion(\+ sub_string(K, _, _, _, "5")),
    forall(member(S, ["stated in 3 \\emph{Aim}, ``\\verb|We ask \\cite{k} about the BCI|''", "to cut: 5 \\emph{How}. R.", "others: 4 \\emph{Methods}"]), assertion(sub_string(T1, _, _, _, S))),
    assertion(\+ sub_string(T1, _, _, _, "99")), assertion(\+ sub_string(T1, _, _, _, "K.")),
    lc_ai:review(message, Ideas, [4], A.put(stated, "subject"), review(_, T3, _)), assertion(sub_string(T3, _, _, _, "not stated. The nearest")),
    lc_ai:review(message, Ideas, [4], A.put(quote, "The BCI, or index, is $x_1$."), review(_, T4, "")), assertion(sub_string(T4, _, _, _, "comes later, in 5 ")),
    lc_ai:review(message, Ideas, [4], A.put(quote, "This is in no idea at all."), review(_, T2, N)), assertion(N \== ""), assertion(\+ sub_string(T2, _, _, _, "stated in")).
test(why_answers) :-
    lc_ai:answer(why, _{verdict:"clear", reason:"R."}, W1), assertion(W1 == why("R.", ai)),
    lc_ai:answer(why, _{verdict:"none", reason:"R."}, W2), assertion(W2 == why("No clear reason: R.", doubt)),
    assertion(\+ lc_ai:answer(why, _{verdict:"maybe", reason:"R."}, _)).
test(json_backslash, S == "$\\text{a} \\neq \\frac{1}{2}$ b") :-
    lc_ai:normalize("$\text{a} \neq \frac{1}{2}$\nb", S).
test(evidence_checked) :-
    Pairs = [ref("k", ["N"], "2020", "T", "")-"The order matters, we found.",
             ref("z", ["N"], "2020", "T", "")-""],
    Item = _{key:"k", quote:"the order matters", reason:"R"},
    lc_ai:evidence(abstracts(Pairs), [_{evidence:[Item, Item.put(quote, "the order is irrelevant"),
                                                  Item.put(key, "other")]}], A),
    A = proposal(_, Text, Note),
    assertion(Text == "\\begin{itemize}\n  \\item \\cite{k}: ``the order matters''. R\n\\end{itemize}"),
    assertion(sub_string(Note, _, _, 0, "abstract: 2")).
test(no_abstract_left_out, Keys == Wanted) :-       % asked in more than one group
    numlist(1, 30, Is),
    findall(ref(K, [], "", "T", "")-A, ( member(I, Is), format(string(K), "k~d", [I]),
                                         length(L, 2000), maplist(=(0'x), L), string_codes(A, L) ), Pairs),
    findall(M, lc_ai:about(abstracts(Pairs), 0, M), Ms), length(Ms, N), assertion(N > 1),
    findall(K, ( member(M, Ms), member(ref(K,_,_,_,_)-_, Pairs), format(string(B), "[~w]", [K]),
                 once(sub_string(M, _, _, _, B)) ), Keys),
    findall(K, member(ref(K,_,_,_,_)-_, Pairs), Wanted).
test(no_ollama, S == "AI: no Ollama at http://127.0.0.1:9. Is it running?") :-
    config(ai, model, _),
    setup_call_cleanup(asserta(lc_config:value(ai, address, 'http://127.0.0.1:9')),
                       ( catch(ai_models(_), E, true), ai_error(E, S) ),
                       retract(lc_config:value(ai, address, 'http://127.0.0.1:9'))).
test(ini_keeps_the_rest, S == "; a\r\n[x]\r\nmodel = no\r\n[ai]\r\n; model = c\r\nmodel = m:1\r\nrole = r\r\n") :-
    config(ai, model, _),
    tmp_file_stream(File, O, [encoding(utf8), newline(posix)]),
    write(O, "; a\r\n[x]\r\nmodel = no\r\n[ai]\r\n; model = c\r\nmodel = old\r\nrole = r\r\n"), close(O),
    setup_call_cleanup(asserta(lc_config:ini_file(File), Ref),
                       once(config_write(ai, model, 'm:1')), erase(Ref)),
    setup_call_cleanup(open(File, read, In, [newline(posix)]), read_string(In, _, S), close(In)),
    delete_file(File).

test(citations_checked) :-
    D = doc([node(1, section, "Related", "", 0, 0),
             node(2, text, "Prior", "Sharples \\cite{s94} forbids invalid orders, while Kahn \\cite{k62} sorts graphs and \\cite{b00} is old.", 0, 60)],
            [arrow(1, 2, solid, "")], []),
    block_cited_keys(D, 1, Ks), assertion(Ks == ["s94", "k62", "b00"]),
    Sources = [source(ref("s94", ["Sharples"], "1994", "WA", ""), pdf,
                      "Link priorities guide ordering as preferences without forbidding any sequence.",
                      "Link priorities guide ordering as preferences without forbidding any sequence."),
               source(ref("k62", ["Kahn"], "1962", "Topo", ""), abstract,
                      "A procedure that orders the nodes of a large network without cycles.",
                      "A procedure that orders the nodes of a large network without cycles."),
               source(ref("b00", ["Bare"], "2000", "Bare", ""), none, "", "")],
    ai_question(citations, D, "T", 2, sources(Sources), question(citations, sources(ClaimPlain, Sources), [Prompt], _)),
    assertion(sub_string(Prompt, _, _, _, "[s94] WA (from local PDF)")),
    assertion(sub_string(Prompt, _, _, _, "[k62] Topo (abstract only)")),
    Reply = _{citations:[
        _{key:"k62", claim:"sorts graphs", verdict:"supported",
          quote:"orders the nodes of a large network", reason:"Matches the abstract."},
        _{key:"s94", claim:"forbids invalid orders", verdict:"contradicted",
          quote:"preferences without forbidding any sequence", reason:"Priorities do not forbid orders."},
        _{key:"k62", claim:"sorts graphs", verdict:"unsure", quote:"", reason:"Details not in abstract."},
        _{key:"s94", claim:"forbids invalid orders", verdict:"supported",
          quote:"made up sentence nowhere in the paper", reason:"Hallucinated."},
        _{key:"s94", claim:"claim not in idea", verdict:"supported",
          quote:"preferences without forbidding any sequence", reason:"Wrong claim."}
    ]},
    lc_ai:check_citations(ClaimPlain, Sources, [Reply], proposal("Citation check", Out, Note)),
    assertion(sub_string(Note, _, _, _, "PDFs read: 1; abstracts read: 1; without text: 1; refused because a quotation was not found: 2")),
    once(sub_string(Out, P1, _, _, "\\textbf{Contradicted} \\cite{s94} (PDF)")),
    once(sub_string(Out, P2, _, _, "\\textbf{Not confirmed} \\cite{k62} (abstract)")),
    once(sub_string(Out, P3, _, _, "Supported \\cite{k62} (abstract)")),
    once(sub_string(Out, P4, _, _, "\\cite{b00}: not checked")),
    assertion((P1 < P2, P2 < P3, P3 < P4)).

test(matrix_checked) :-
    D0 = doc([node(1, text, "Related", "WE \\cite{we} uses a tree, and Masson \\cite{m25} edits stories.", 0, 0),
              node(2, text, "Compare", "Table~\\ref{tab:cmp} compares them.", 0, 60),
              node(3, 'table', "Tools", "\\begin{tabular}{ll} WE \\cite{we} & free graph \\\\ Ghost \\cite{undisc} & tree \\end{tabular}", 0, 120)],
             [arrow(1, 2, solid, "is required by")],
             [3-"tab:cmp"]),
    Sources = [source(ref("we", ["Smith"], "1987", "WE", ""), abstract,
                      "Notes are copied into a strict hierarchy before reading.",
                      "Notes are copied into a strict hierarchy before reading.")],
    ai_question(matrix, D0, "T", 3, matrix([1, 2, 3], Sources),
                question(matrix, matrix(TablePlain, Ideas, Sources, Undiscussed, Omitted), [Prompt], _)),
    assertion(Undiscussed == ["undisc"]),
    assertion(Omitted == ["m25"]),
    assertion(sub_string(Prompt, _, _, _, "[we] WE (abstract only)")),
    Reply = _{mismatches:[
        _{cell:"free graph", where:"idea", idea:1, key:"", quote:"uses a tree", reason:"Idea 1 says WE uses a tree."},
        _{cell:"free graph", where:"reference", idea:0, key:"we", quote:"copied into a strict hierarchy", reason:"Abstract says hierarchy."},
        _{cell:"not in table", where:"idea", idea:1, key:"", quote:"uses a tree", reason:"Hallucinated cell."},
        _{cell:"free graph", where:"reference", idea:0, key:"we", quote:"invented quote not in abstract", reason:"Hallucinated quote."}
    ]},
    lc_ai:check_matrix(TablePlain, Ideas, Sources, Undiscussed, Omitted, Reply, proposal("Table check", Out, Note)),
    assertion(Note == "refused because a quotation was not found: 2"),
    forall(member(Expected, [
               "Cell ``free graph'' vs.~idea 1 \\emph{Related}, ``uses a tree''",
               "Cell ``free graph'' vs.~\\cite{we} (abstract), ``copied into a strict hierarchy''",
               "not discussed in any text of the article: \\cite{undisc}",
               "Cited in the linked texts, not included in this table: \\cite{m25}"
           ]),
           assertion(sub_string(Out, _, _, _, Expected))).

:- end_tests(ai).

:- begin_tests(config, [cleanup(retractall(lc_config:loaded))]).   % back to the real file

ini(Text) :-
    tmp_file_stream(File, O, [encoding(utf8), extension(ini)]), write(O, Text), close(O),
    call_cleanup(config_read(File), delete_file(File)).

shipped(Ini) :-
    program_file('logicalcompose.ini', Ini).

test(shipped_file, Ps == []) :-
    shipped(Ini), config_read(Ini), config_problems(Ps),
    latex_commands(Cs), length(Cs, N), assertion(N > 50).
%   Every command of the shipped file, as the list inserts it, in one article
test(commands_compile) :- plunit_latex:in_dir(plunit_config:all_commands).
all_commands(_, Tex) :-
    shipped(Ini), config_read(Ini), latex_commands(Cs),
    findall(S, ( member(command(T, D), Cs),
                 \+ ( member(X, ["\\item", "\\caption", "includegraphics"]),
                      sub_string(T, _, _, _, X), \+ sub_string(T, 0, _, _, "\\begin{table}"),
                      \+ sub_string(T, _, _, _, "\\end{") ),
                 \+ sub_string(T, _, _, _, "includegraphics"),
                 lc_complete:command_choice(command(T, D), choice(_, I0, Back)),
                 sub_string(I0, Before, Back, 0, After), sub_string(I0, 0, Before, _, Start),
                 atomics_to_string([Start, " x", After], I),    % something typed at the caret
                 ( sub_string(D, _, _, 0, "(math)") -> format(string(S), "$~w$~n", [I])
                 ; format(string(S), "~w~n", [I]) ) ), Ss),
    length(Ss, N), assertion(N > 60),
    atomics_to_string(Ss, Text),
    empty_doc(D0), add_node(D0, text, "A", 0-0, D1, 1), update_node(D1, 1, text, "A", Text, Doc),
    export_tex(Doc, Tex),
    compile_tex(Tex, R), assertion(R = ok(_)).

test(values, L-S-C == english-7-'#fff0c9') :-
    ini("; x\n[Article]\nlanguage = english\n[scrolling]\nspeed=3\nspeed = 7\n"),
    config(article, language, L), config(scrolling, speed, S), config(colours, subsection, C).
test(problems, Ps == ["line 2: wrong value for section: red", "line 4: unknown section [no]",
                      "line 7: a command must start with \\"]) :-
    ini("[colours]\nsection = red\n\n[no]\nx = 1\n[commands: a]\nb = c\n"),
    config_problems(Ps), config(colours, section, C), assertion(C == '#ffd98a').
test(missing_file) :-
    config_read('no such file.ini'), config_problems([_]),
    config(article, language, italian), latex_commands([_|_]).
test(literal, Cs == [command("\\nu", "nu % \\n"), command("\\a=<>", "x = y")]) :-
    ini("[commands: x]\n\\nu = nu % \\n\n\\a=<> = x = y\n"), latex_commands(Cs).

typed(Text, Found) :-
    completion_context(Text, C), choices(C, [], Cs),
    findall(I-B, member(choice(_, I, B), Cs), Found).
commands :- ini("[commands: x]\n\\item <> = i\n\\begin{itemize}<nl>  \\item <><nl>\\end{itemize} = l\n\\Gamma = G\n\\gamma = g\n").

test(command, F == ["\\item "-0, "\\begin{itemize}\n  \\item \n\\end{itemize}"-14]) :-
    commands, typed("a \\ite", F).
test(begin, F == ["\\begin{itemize}\n  \\item \n\\end{itemize}"-14]) :-
    commands, typed("\\begin{it", F).
test(capitals, F == ["\\gamma"-0, "\\Gamma"-0]) :- commands, typed("$\\g", F).
test(already_complete, F == []) :- commands, typed("\\item", F0), F0 = [_|_],
    ini("[commands: x]\n\\alpha = a\n"), typed("\\alpha", F).
test(command_in_options) :-         % the last backslash is in the brackets
    forall(member(T-C, ["\\cite[p.\\ 5]{kahn"-cite("kahn"), "\\citep[see \\emph{x}]{a, ka"-cite("ka"),
                        "\\cref{a} \\cite[\\S 2][\\& ff.]{k"-cite("k"), "\\cite[see \\em"-command("em"),
                        "\\cite{\\em"-command("em")]),
           ( completion_context(T, C0) -> assertion(C0 == C) ; assertion(T == found) )).
test(no_context) :-                 % null control
    forall(member(T, ["\\cite{a} \\emph{x", "\\cite[\\S]{a} \\&", "\\cite{\\& b", "abc", "a\\\\", "\\\\ite", "\\item x", "\\begin{a}"]),
           assertion(\+ completion_context(T, _))).

:- end_tests(config).

%   The arrows written in the texts: @{label}{number}

:- begin_tests(links, [setup(shipped_labels), cleanup(session_reset)]).

shipped_labels :- plunit_config:shipped(Ini), config_read(Ini).

%   A(1), B(2), C(3), D(4) from top to bottom, all texts

four :-
    session_reset,
    session_set_link_style(solid),
    forall(nth1(I, ["A", "B", "C", "D"], T),
           ( Y is I*100, string_lower(T, S), session_do(add(text, T, S, 10-Y), ok(I)) )).

type_in(Id, Text) :-
    session_doc(D), doc_node(D, Id, node(_, K, T, _, _, _)), !,
    session_edit(Id, K, T, Text).
says(Id, Text) :- session_doc(D), once(doc_node(D, Id, node(_, _, _, Text, _, _))).
arrows(As) :- session_doc(doc(_, As, _)).

test(read, L == [link("supported by", 4), link("", 12), link("a {b} c", 1)]) :-
    text_links("x @{supported by}{4}, y@{}{12}\n@{a {b} c}{1}", L).
test(not_links) :-                  % null control
    forall(member(T, ["me@site.org", "\\begin{tabular}{@{}ll@{}}", "{@{\\hspace{1em}}l}", "@{x}", "@{x}{}",
                      "@{x}{a}", "@{x} {4}", "@{x\ny}{4}", "@ {x}{4}", "\\makeatletter\\@foo{x}{4}"]),
           ( text_links(T, L), assertion(L == []), without_links(T, S), assertion(S == T) )).
test(without) :-
    forall(member(T-S, ["a @{x}{1}."-"a.", "a @{x}{1} b"-"a b", "a @{x}{1}b"-"a b", "a@{x}{1}"-"a",
                        "@{x}{1} a"-"a", "@{x}{1}"-"", "a\n@{x}{1}"-"a", "a\n\n@{x}{1} @{y}{2}\n"-"a\n\n%\n",
                        "a\n@{x}{1}\nb"-"a\n%\nb", "a % c\n@{x}{1}"-"a % c", "a\n\nb @{x}{1}"-"a\n\nb"]),
           ( without_links(T, S0), assertion(S0 == S) )).

test(inverse, As == [arrow(1, 3, dotted, "supports")]) :-
    four, type_in(3, "c @{supported by}{1}"), session_settle_links, arrows(As).
test(direct, As == [arrow(3, 1, dotted, "supports")]) :-
    four, type_in(3, "c @{Supports}{1}"), session_settle_links, arrows(As).
test(no_label, As == [arrow(1, 3, solid, "")]) :-
    four, type_in(3, "c @{}{1}"), session_settle_links, arrows(As).
test(own_label, As == [arrow(1, 3, dotted, "see also")]) :-
    four, session_set_link_style(dotted), type_in(3, "c @{see also}{1}"), session_settle_links, arrows(As).
test(drawn, T1-T2 == "c @{supported by}{1}"-"a") :-
    four, session_do(connect(1-3, dotted), ok), says(3, T0), assertion(T0 == "c @{}{1}"),
    session_do(change_arrow(1-3, dotted, dotted, "supports", why("so", author)), ok),
    says(3, T1), says(1, T2).
test(drawn_elsewhere, T == "\\begin{x}\nc\n\\end{x}\n@{}{1}") :-
    four, type_in(3, "\\begin{x}\nc\n\\end{x}\n"), session_do(connect(1-3), ok), says(3, T).
test(deleted_in_the_graph, T-As == "c, d"-[]) :-
    four, type_in(3, "c @{supported by}{1}, d @{supported by}{1}"), session_settle_links,
    session_do(disconnect(1-3, dotted), ok), says(3, T), arrows(As).
test(deleted_in_the_text, As == []) :-
    four, type_in(3, "c @{supported by}{1}"), session_settle_links, type_in(3, "c"), session_settle_links, arrows(As).
test(reason_kept, As-W == [arrow(1, 3, dotted, "extends")]-why("so", author)) :-
    four, session_do(connect(1-3, dotted), ok),
    session_do(change_arrow(1-3, dotted, dotted, "supports", why("so", author)), ok),
    type_in(3, "c @{extended by}{1}"), session_settle_links,
    arrows(As), session_doc(D), arrow_why(D, 1-3, dotted, W).

test(numbers_follow, T-T4 == "c @{supported by}{2}"-"d @{}{1}") :-      % B goes to the top
    four, type_in(3, "c @{supported by}{1}"), type_in(4, "d @{}{2}"), session_settle_links,
    session_do(reorder(2, 1), ok), says(3, T), says(4, T4).
test(order_changed_by_link, O-T1-T3 == [2,3,1,4]-"a @{}{2}"-"c @{supported by}{1}") :-
    four, type_in(3, "c @{supported by}{2}"), session_settle_links,
    type_in(1, "a @{}{3}"), session_settle_links,
    session_doc(D), doc_order(D, O), says(1, T1), says(3, T3).
test(idea_deleted, T == "c @{}{1}") :-
    four, type_in(3, "c @{supported by}{1} @{}{2}"), session_settle_links, session_do(delete(1), ok), says(3, T).

test(refused, Ps == ["there is no idea with this number", "it is the number of this same idea",
                     "the arrow would close a cycle", "the same arrow is already written once"]) :-
    four, session_do(connect(1-2), ok), session_do(connect(2-3), ok), says(1, _),
    type_in(1, "a @{x}{9} @{x}{1} @{x}{3} @{}{4} @{}{4}"), session_settle_links,
    session_doc(D), doc_order(D, [4,1,2,3]),
    session_link_problems(Problems),
    findall(P, ( member(1-M, Problems), sub_string(M, B, 2, A, ": "), B > 0, sub_string(M, _, A, 0, P) ), Ps),
    problems(All), assertion(( member(problem(warning, 1, M1), All), sub_string(M1, _, _, _, "cycle") )).

test(one_undo_step) :-
    four, session_doc(D0),
    type_in(3, "c @{supported by}{1"), type_in(3, "c @{supported by}{1}"), session_settle_links,
    session_doc(D1), session_undo, session_doc(D2), assertion(D2 == D0),
    session_redo, session_doc(D3), assertion(D3 == D1),
    session_do(connect(2-3), ok), session_undo, session_doc(D4), assertion(D4 == D1).

test(article_without) :-            % the LaTeX is the same with and without
    four, type_in(3, "c.\n\nMore"), session_do(connect(1-3, dotted), ok), session_article_doc(D),
    doc_body(D, S1), assertion(\+ sub_string(S1, _, _, _, "@{")),
    session_do(disconnect(1-3, dotted), ok), session_article_doc(E), doc_body(E, S2), assertion(S1 == S2),
    says(3, T), assertion(T == "c.\n\nMore").
test(proposals, T == "") :-         % they write nothing in the texts
    four, session_do(propose(1, "supports", "P", "", 10-500), ok(I)), says(I, T).
test(rewritten, T-A == "new @{}{1}\nd"-"old\nd") :-
    four, type_in(3, "old @{}{1}\nd"), session_settle_links,
    session_do(rewrite(3, 0, 11, "new\n"), ok), says(3, T),
    once(session_article_doc(D)), once(doc_node(D, 3, node(_, _, _, A, _, _))).
test(put_back, T == "old @{}{1}\nd") :-
    four, type_in(3, "old @{}{1}\nd"), session_settle_links,
    session_do(rewrite(3, 0, 11, "new\n"), ok), session_do(put_back(3), ok), says(3, T).
test(write_all, Ts == ["a", "b @{required}{1}", "c @{supported by}{1}"]) :-
    four, empty_doc(E), foldl([I, D0, D]>>(sub_atom(abc, I, 1, _, A), atom_string(A, S), I1 is I+1, Y is I1*100,
                               add_node(D0, text, "t", 10-Y, D1, I1), update_node(D1, I1, text, "t", S, D)), [0,1,2], E, D2),
    add_arrow(D2, arrow(1, 3, dotted, "supports"), ok(D3)), add_arrow(D3, arrow(1, 2, solid, "required"), ok(D4)),
    tmp_file(lc, F), save_doc(F, D4), session_load(F), says(3, "c"),    % nothing by itself
    session_do(write_links, ok), findall(T, ( member(J, [1,2,3]), says(J, T) ), Ts).
test(stored) :-
    four, type_in(3, "c @{supported by}{1}"), tmp_file(lc, F), session_save(F), session_doc(D),
    session_load(F), session_doc(D1), assertion(D1 == D), assertion(\+ session_dirty).
test(syntax, Ps == [part(link, 2, 9)]) :- syntax_parts("a @{x y}{1} me@b.c", text, Ps).

%   Whatever is done, each number leads to the idea of the arrow

test(random, [forall(between(1, 40, Seed))]) :-
    set_random(seed(Seed)), four,
    forall(between(1, 30, _),
           ( random_between(1, 4, A), random_between(1, 4, B), random_member(L, ["supports", "", "x", "leads to"]),
             random_member(St, [solid, dotted]),
             random_member(Do, [ session_do(connect(A-B, St), _), session_do(reorder(A, B), _),
                                 session_do(disconnect(A-B, St), _), session_do(change_arrow(A-B, St, St, L, same), _),
                                 session_undo, session_redo ]),
             ( ( A == B ; session_doc(D0), member(M, [A, B]), \+ doc_node(D0, M, _) ) -> true ; arrows(As0), Do = session_do(change_arrow(_, _, _, _, _), _),
               \+ member(arrow(A, B, St, _), As0) -> true ; ignore(Do) ) )),
    session_doc(D), doc_order(D, O), D = doc(_, As, _),
    findall(X-N, ( member(X, O), says(X, T), text_links(T, Ls), member(link(_, N), Ls) ), Written),
    findall(X-N, ( member(arrow(A1, X, _, _), As), nth1(N, O, A1) ), Drawn),
    msort(Written, W), msort(Drawn, Dr), assertion(W == Dr),
    link_problems(D, solid, Ps), assertion(Ps == []).

test(contexts) :-
    forall(member(T-C, ["a @"-link_label("", 1), "@"-link_label("", 1), "a @{supp"-link_label("supp", 6),
                        "a @{supported by}{"-link_number("supported by", ""), "\\emph{b} @{}{4"-link_number("", "4")]),
           ( completion_context(T, C0) -> assertion(C0 == C) ; assertion(T == found) )),
    forall(member(T, ["me@", "\\begin{tabular}{@{", "{l@{", "a @{x}{4}", "a @{x}{4} b", "a @b"]),
           assertion(\+ completion_context(T, _))).
test(labels) :-
    link_labels(Ls), choices(link_label("", 1), Ls, Cs), Cs = [choice(_, "@{defined by}{}", 1)|_],
    last(Cs, choice("(no label)", "@{}{}", 1)),
    choices(link_label("supp", 6), Ls, [choice(_, "@{supported by}{}", 1)]).
test(ideas, L == ["1   A", "3   C   (would close a cycle)", "4   D   (would close a cycle)"]) :-
    four, session_do(connect(2-3), ok), session_do(connect(3-4), ok), session_doc(D),
    link_ideas(D, 2, "required", solid, Is0),
    findall(idea(N, T, W), ( member(idea(N, I, W), Is0), doc_node(D, I, node(_, _, T, _, _, _)) ), Is),
    choices(link_number("x", ""), Is, Cs), findall(X, member(choice(X, _, _), Cs), L),
    link_ideas(D, 2, "supported by", solid, Dotted), assertion(\+ memberchk(idea(_, _, cycle), Dotted)).
test(rest) :-
    forall(member(q(C, A, R), [q(link_label("", 1), "} x", 0-""), q(link_label("s", 3), "upp}{12} x", 8-"12"),
                               q(link_label("", 2), "}{} x", 3-""), q(link_label("", 2), "", 0-""),
                               q(link_label("", 2), " b} c", 0-""), q(link_number("", ""), "12} x", 3-""), q(link_number("", ""), "}.", 1-"")]),
           ( link_rest(C, A, L, N), assertion(L-N == R) )).

:- end_tests(links).

:- begin_tests(notes).

test(note_of_an_idea) :-
    D0 = doc([node(2, figure, "Fig", "x", 0, 60), node(1, text, "A", "a", 0, 0)],
             [arrow(1, 2, solid, "")], [2-"fig:1"]),
    set_note(D0, 1, "Why does it matter?\n- First point", D1),
    set_note(D1, 2, "Redraw with sharper labels.", D2),
    assertion(valid_doc(D2)),
    assertion(\+ set_note(D0, 99, "x", _)),
    assertion(doc_label(D2, 2, "fig:1")),
    assertion(\+ doc_label(D2, 1, _)),
    assertion(node_note(D2, 1, "Why does it matter?\n- First point")),
    assertion(node_note(D2, 2, "Redraw with sharper labels.")),
    doc_body(D2, Body),
    assertion(\+ sub_string(Body, _, _, _, "Why does it matter")),
    assertion(\+ sub_string(Body, _, _, _, "sharper labels")),
    doc_triples(D2, 'http://example.org/lc#', Triples),
    assertion(\+ ( member(rdf(_, _, literal(Lit)), Triples),
                   atom(Lit), sub_atom(Lit, _, _, _, 'Why does it matter') )),
    tmp_file_stream(File, O, [encoding(utf8), extension(lcp)]), close(O),
    call_cleanup(( save_doc(File, D2), load_doc(File, D3) ), delete_file(File)),
    assertion(D3 == D2),
    delete_node(D2, 2, D4),
    assertion(\+ node_note(D4, 2, _)),
    assertion(node_note(D4, 1, "Why does it matter?\n- First point")),
    set_note(D4, 1, "", D5),
    assertion(\+ node_note(D5, _, _)).

test(example_article_has_notes) :-          % none of them is printed
    program_file('examples/example-article.lcp', Path),
    load_doc(Path, Doc),
    findall(Note, node_note(Doc, _, Note), Notes),
    assertion(Notes \== []),
    doc_body(Doc, Body),
    forall(member(Note, Notes), assertion(\+ sub_string(Body, _, _, _, Note))).

test(old_examples_open_without_notes) :-
    program_file(examples, Dir),
    forall(member(Name, ['example.lcp']),
           ( directory_file_path(Dir, Name, Path),
             load_doc(Path, Doc),
             assertion(valid_doc(Doc)),
             assertion(\+ node_note(Doc, _, _)) )).

test(session_note_undo_redo) :-
    session_reset,
    session_do(add(text, "Intro", 0-0), ok(1)),
    session_doc(D0),
    session_do(note(1, "State the gap clearly."), ok),
    session_doc(D1),
    assertion(node_note(D1, 1, "State the gap clearly.")),
    session_undo,
    session_doc(D2),
    assertion(D2 == D0),
    session_redo,
    session_doc(D3),
    assertion(D3 == D1),
    session_do(note(1, ""), ok),
    session_doc(D4),
    assertion(D4 == D0).

:- end_tests(notes).

:- begin_tests(blueprints, [setup(blueprint_labels), cleanup(session_reset)]).

blueprint_labels :- plunit_config:shipped(Ini), config_read(Ini).

blueprint(Path) :-
    program_dir(Dir),
    directory_file_path(Dir, 'blueprints/*.lcp', Pattern),
    expand_file_name(Pattern, Paths),
    member(Path, Paths).

test(shipped, true(N == 2)) :-
    aggregate_all(count, blueprint(_), N).

test(empty_ideas_with_notes, forall(blueprint(File))) :-
    load_doc(File, Doc), Doc = doc(Nodes, Arrows, _),
    assertion(valid_doc(Doc)),
    forall(member(node(Id, _, Title, Text, _, _), Nodes),
           ( assertion(Title \== ""), assertion(Text == ""),
             assertion(node_note(Doc, Id, _)) )),
    findall(L, arrow_inverse_label(L), Labels),
    forall(member(arrow(A, B, Style, Label), Arrows),
           ( assertion(arrow_why(Doc, A-B, Style, why(_, author))),
             assertion(memberchk(Label-Style, Labels)) )),
    doc_body(Doc, Body),
    assertion(\+ ( node_note(Doc, _, Note), sub_string(Body, _, _, _, Note) )).

arrow_inverse_label(Label-Style) :-
    arrow_labels(Ls), member(Label-Style, Ls).

test(new_project_has_no_file, forall(blueprint(File))) :-
    session_load_blueprint(File),
    assertion(\+ session_file(_)),
    assertion(\+ session_dirty),
    session_doc(Doc),
    session_do(note(1, ""), ok),
    assertion(session_dirty),
    tmp_file(lc, Copy),
    call_cleanup(( session_save(Copy), load_doc(File, Doc1) ), delete_file(Copy)),
    assertion(Doc1 == Doc).

:- end_tests(blueprints).
