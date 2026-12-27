/*  LogicalCompose: the PDF window, its pages, and compiling LaTeX in the
    background.
*/
:- module(lc_pdf,
          [ last_pdf/4,
            forget_last_pdf/0,
            compile_in_background/5,
            finish_compile/6,
            line_range/4,
            open_pdf/1
          ]).
:- encoding(utf8).
:- use_module(library(pce)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(lc_canvas).
:- use_module(lc_config).
:- use_module(lc_latex).
:- use_module(lc_problems).
:- use_module(lc_session).
:- use_module(lc_synctex).

                /*******************************
                *         PAGES OF THE PDF     *
                *******************************/

%   The image of a page is loaded when the page is drawn, and only the last
%   ones stay in memory: a page takes some 15 Mb on a 4K screen.

:- pce_begin_class(lc_pdf_page, box, "A page of the PDF").

variable(file,  name,   get,  "PNG file").
variable(page,  int,    get,  "Number of the page").
variable(image, image*, both, "The contents, if loaded").

initialise(P, File:name, N:int, W:int, H:int) :->
    send_super(P, initialise, W, H),
    send(P, slot, file, File),
    send(P, slot, page, N).

'_redraw_area'(P, A:area) :->
    send_super(P, '_redraw_area', A),
    (   get(P, image, @nil)
    ->  send(P, image, image(P?file)),
        send(P?window, loaded, P)
    ;   true
    ),
    get(P?area, position, point(X, Y)),
    send(P, draw_image, P?image, X, Y).

:- pce_end_class(lc_pdf_page).

:- pce_begin_class(lc_pdf_view, picture, "The last PDF").

variable(files,      name,           get, "Folder of the last PDF").
variable(resolution, int,            get, "Pixels for each inch").
variable(loaded,     chain := new(chain), get, "Pages with an image").

initialise(V, Files:name, Dpi:int, Pages:prolog) :->
    Pages = [page(_, W, H)|_],
    px(40, Margins), % and the scroll bar
    VW is W+Margins, VH is H+Margins,
    get(@display, size, size(_, DH)),
    Height is min(VH, DH*3//4),
    send_super(V, initialise, 'PDF', size(VW, Height)),
    send(V, name, pdf),
    send(V, background, grey85),
    send(V, recogniser,
         click_gesture(left, '', double,
                       message(V, clicked, ?(@event, position, V)))),
    send(V, show, Files, Dpi, Pages).

show(V, Files:name, Dpi:int, Pages:prolog) :->
    "Show another PDF, at the same height"::
    get(V, visible, area(_, Y, _, _)),
    send(V, slot, files, Files),
    send(V, slot, resolution, Dpi),
    send(V?loaded, clear),
    send(V, clear),
    px(8, Gap),
    foldl(add_page(V, Gap), Pages, 1-Gap, _),
    send(V, scroll_to, point(0, Y)).

loaded(V, P:lc_pdf_page) :->
    get(V, loaded, Ps),
    send(Ps, append, P),
    (   get(Ps, size, N), N > 6
    ->  get(Ps, delete_head, Old),
        send(Old, image, @nil)
    ;   true
    ).

clicked(V, Pos:point) :->
    "Double-click: go to the text of that place"::
    ( get(V, find, Pos, message(@arg1, instance_of, lc_pdf_page), P),
        get(V?frame, hypered, main_window, F)
    -> get(V, resolution, Dpi),
        object(Pos, point(MX, MY)),
        get(P?area, position, point(PX, PY)),
        X is (MX-PX)*72/Dpi, Y is (MY-PY)*72/Dpi,
        send(F, pdf_clicked, P?page, X, Y)
    ; true
    ).

show_place(V, Place:prolog) :->
    "A frame around a place given in points"::
    Place = place(N, X0, Y0, W0, H0),
    get(V, find, @default,
        and(message(@arg1, instance_of, lc_pdf_page), @arg1?page == N), P),
    get(V, resolution, Dpi),
    get(P?area, position, point(PX, PY)),
    px(3, D),
    X is PX + round(X0*Dpi/72)-D,  Y is PY + round(Y0*Dpi/72)-D,
    W is round(W0*Dpi/72)+2*D,     H is round(H0*Dpi/72)+2*D,
    ignore(( get(V, member, place, Old), send(Old, free) )),
    send(V, display, new(B, box(W, H)), point(X, Y)),
    send(B, name, place),
    config(colours, 'transition border', Colour),
    send(B, colour, colour(Colour)),
    px(2, Pen),
    send(B, pen, Pen),
    get(V, visible, area(_, VY, _, VH)),
    (   Y > VY, Y+H < VY+VH
    ->  true
    ;   Top is max(0, Y-VH//4),
        send(V, scroll_to, point(0, Top))
    ).

:- pce_end_class(lc_pdf_view).

add_page(V, Gap, page(File, W, H), N-Y, N1-Y1) :-
    send(V, display, lc_pdf_page(File, N, W, H), point(Gap, Y)),
    N1 is N+1,
    Y1 is Y+H+Gap.

%   The files of the last PDF, and the document it was made from. The folder
%   is temporary.

:- dynamic last_pdf/4.                      % Files, Dpi, Pages, Doc

new_last_pdf(Files, Dpi, Pages, Doc) :-
    forget_last_pdf,
    assertz(last_pdf(Files, Dpi, Pages, Doc)).

forget_last_pdf :-
    forall(retract(last_pdf(Files, _, _, _)), delete_folder(Files)).


:- at_halt(forget_last_pdf).

compile_in_background(F, N, Tex, Doc, Dpi) :-
    tmp_file(logicalcompose, Files),
    make_directory(Files),
    catch(( compile_tex(Tex, Files, Result, logs(Log, BibLog)),
            log_problems(Tex, Log, BibLog, Problems) ),
          E,
          ( Result = exception(E), Problems = [] )),
    (   Result = ok(_),
        config(pdf, viewer, window),
        catch(pdf_pages(Files, Dpi, Pages), _, fail)
    ->  Last = last_pdf(Files, Dpi, Pages, Doc)
    ;   Last = none,
        delete_folder(Files)
    ),
    in_pce_thread(finish_compile(F, N, Doc, Result, Problems, Last)).

finish_compile(_, N, _, _, _, Last) :-      % the PDF of that project is in its folder
    \+ session_number(N),
    !,
    ( Last = last_pdf(Files, _, _, _) -> delete_folder(Files) ; true ).
finish_compile(F, _, Doc, Result, Problems, Last) :-
    (   Last = last_pdf(Files, Dpi, Pages, _)
    ->  new_last_pdf(Files, Dpi, Pages, Doc)
    ;   true
    ),
    (   object(F)
    ->  problems_compiled(Doc, Problems),
        send(F, compiled, Result),
        (   Last \== none
        ->  send(F, open_pdf_window)
        ;   Result = ok(Pdf)
        ->  open_pdf(Pdf)
        ;   true
        )
    ;   true
    ).

%   From Start to End, line K of Text

line_range(Text, K, Start, End) :-
    split_string(Text, "\n", "", Lines),
    length(Before, K),
    append(Before, _, Lines),
    append(Before0, [Line], Before),
    foldl(add_length, Before0, 0, Start),
    string_length(Line, L),
    End is Start+L.

add_length(Line, N0, N) :-
    string_length(Line, L),
    N is N0+L+1.

:- if(current_prolog_flag(windows, true)).
open_pdf(Pdf) :- catch(win_shell(open, Pdf), _, true).
:- else.
open_pdf(_).
:- endif.
